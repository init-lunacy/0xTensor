import AppKit
import CoreGraphics
import Network
import Observation

/// Only explicit setup creates invitations. Resume requires a saved device credential.
@MainActor @Observable final class PhoneHost {
    let settings: PhonePermissions
    var modelProblem: String?
    @ObservationIgnored private var speechJob: Task<Void, Never>?
    @ObservationIgnored private var speechConsent = UUID()
    init(defaults: UserDefaults = .standard) {
        settings = PhonePermissions(defaults: defaults)
        settings.speechRevoked = { [weak self] in self?.cancelSpeech() }
    }

    private func cancelSpeech() {
        store?.live.close(phoneOnly: true)
        speechConsent = UUID()
        speechJob?.cancel()
        speechJob = nil
    }
    private(set) var invitation: PhoneGrant?
    private(set) var verification: String?
    private(set) var available = false
    private(set) var listening = false
    private(set) var connected = false
    private(set) var issue: String?
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var link: PhoneLink?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    static let invitationLifetime: Duration = .seconds(90)
    private(set) var deadline: ContinuousClock.Instant?
    @ObservationIgnored private weak var store: Workspace?
    private var enabled: Bool { store?.ready == true && store?.locked == false }
    var authorizedLink: PhoneLink? {
        guard connected, enabled, unlockedSession, !settings.paused else { return nil }
        return link
    }
    private var unlockedSession: Bool {
        #if DEBUG
        if let fixtureSession { return fixtureSession() }
        #endif
        return Self.consoleUnlocked
    }
    static var consoleUnlocked: Bool {
        guard let state = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return state["kCGSSessionOnConsoleKey"] as? Bool == true
            && state["CGSSessionScreenIsLocked"] as? Bool != true
    }

    /// The only automatic entry point. A missing or inaccessible key leaves sharing off.
    func resume(_ workspace: Workspace) {
        guard settings.shouldResume, workspace.acceptsCommands,
              !workspace.engine.standalone, listener == nil, unlockedSession else { return }
        do {
            guard let grant = try DeviceCredential.load() else { return }
            store = workspace
            refreshModels(workspace)
            listen(grant)
        } catch { issue = "Unlock Keychain to resume iPhone sharing." }
    }

    private func refreshModels(_ workspace: Workspace) {
        settings.refresh(workspace)
        Task { [weak self, weak workspace] in
            guard let workspace else { return }
            await workspace.catalog.refreshImports()
            self?.settings.refresh(workspace)
        }
    }

    func pauseByUser() {
        settings.paused = true
        pause()
    }

    func enable(_ workspace: Workspace) {
        guard workspace.acceptsCommands, listener == nil, unlockedSession else { return }
        store = workspace
        issue = nil
        settings.paused = false
        refreshModels(workspace)
        do {
            if let grant = try DeviceCredential.load() {
                listen(grant)
            } else {
                let token = PhoneGrant()
                invitation = token
                let end = ContinuousClock.now + Self.invitationLifetime
                deadline = end
                expiry = Task { [weak self] in
                    do { try await Task.sleep(until: end, clock: .continuous) } catch { return }
                    guard let self, deadline == end else { return }
                    pause()
                    issue = "Code expired. Enable sharing to get a new one."
                }
                listen(token)
            }
        } catch { issue = "Couldn’t open the pairing key. Check Keychain access." }
    }

    func pause() {
        #if DEBUG
        fixtureSession = nil
        #endif
        cancelSpeech()
        modelProblem = nil
        store?.phoneOffer = nil
        store?.incomingDraft = nil
        store?.microphoneTicket = nil
        expiry?.cancel()
        deadline = nil
        listener?.cancel()
        listener = nil
        listening = false
        link?.close()
        link = nil
        verification = nil
        invitation = nil
        available = false
        connected = false
    }

    func forget() {
        pauseByUser()
        do {
            try DeviceCredential.remove()
            settings.resetAccess()
            issue = nil
        } catch { issue = "Access paused. Couldn’t remove the key. Unlock Keychain and retry." }
    }

    var finishingPairing: Bool { invitation != nil && deadline == nil && listening }

    /// Consume before Keychain can prompt. A failed delivery requires a fresh invitation.
    func consumeInvitation(now: ContinuousClock.Instant = .now) -> Bool {
        guard listening, invitation != nil, verification != nil, let deadline, deadline > now else { return false }
        expiry?.cancel()
        self.deadline = nil
        verification = nil
        return true
    }

    func approve() {
        guard !finishingPairing else { return }
        guard enabled, unlockedSession, let link, consumeInvitation() else { pause(); return }
        // Rotate both the credential and the listener after approval. Never
        // promote an invitation to a persistent credential, even on retry.
        var number = UInt16.random(in: 49152...65535)
        if listener?.port?.rawValue == number { number = number == 65535 ? 49152 : number + 1 }
        let grant = PhoneGrant().routed(to: NWEndpoint.Port(rawValue: number)!)
        do { try DeviceCredential.save(grant) } catch {
            pause()
            issue = "Couldn’t save the device key. Forget the previous pairing and retry."
            return
        }
        guard self.link === link, finishingPairing else { return }
        guard enabled, unlockedSession else { pause(); return }
        link.send(PhoneResponse.paired(grant)) { [weak self, weak link] in
            guard let self, let link, self.link === link else { return }
            pause()
            if enabled && unlockedSession { listen(grant) }
        }
    }

    #if DEBUG
    @ObservationIgnored private var fixtureSession: (() -> Bool)?
    func fixture(_ workspace: Workspace, grant: PhoneGrant, session: (() -> Bool)? = nil) {
        precondition(listener == nil && link == nil)
        fixtureSession = session
        store = workspace
        listen(grant, loopback: true)
    }
    func previewInvitation(code: String? = nil) {
        precondition(listener == nil && link == nil)
        invitation = PhoneGrant()
        deadline = .now + Self.invitationLifetime
        available = true
        listening = true
        verification = code
    }
    var fixturePort: NWEndpoint.Port? { listener?.port }
    #endif

    private func listen(_ key: PhoneGrant, loopback: Bool = false, useHint: Bool = true) {
        #if DEBUG
        if !loopback { fixtureSession = nil }
        #endif
        do {
            let params = key.parameters()
            params.acceptLocalOnly = true
            params.requiredInterfaceType = loopback ? .loopback : .wifi
            let preferred = useHint ? key.route?.port : nil
            let service = try NWListener(using: params, on: preferred ?? .any)
            if !loopback { service.service = .init(name: key.name, type: PhoneGrant.service) }
            service.stateUpdateHandler = { [weak self, weak service] state in
                MainActor.assumeIsolated { [weak self] in
                    guard let self, let service, self.listener === service else { return }
                    switch state {
                    case .ready:
                        if invitation != nil, let port = service.port { invitation = key.routed(to: port) }
                        issue = nil
                        available = true
                    case .waiting:
                        available = false
                        issue = "Waiting for the local network. Check Local Network access in System Settings."
                    case .failed(.posix(.EADDRINUSE)) where preferred != nil:
                        // A different service may occupy the saved port on a later launch.
                        service.cancel()
                        listen(key, useHint: false)
                    case .failed:
                        pause()
                        issue = "Check Local Network permission and Wi-Fi, then retry."
                    default: break
                    }
                }
            }
            service.newConnectionHandler = { [weak self, weak service] connection in
                MainActor.assumeIsolated {
                    guard let self, let service, self.listener === service, self.enabled, self.unlockedSession,
                          self.link == nil else { connection.cancel(); return }
                    self.accept(connection)
                }
            }
            listening = true
            listener = service
            service.start(queue: .main)
        } catch {
            pause()
            issue = "Couldn’t start local sharing."
        }
    }

    private func accept(_ connection: NWConnection) {
        let peer = PhoneLink(connection)
        link = peer
        peer.closed = { [weak self, weak peer] in
            guard let self, link === peer else { return }
            cancelSpeech()
            connected = false
            verification = nil
            link = nil
            if finishingPairing {
                pause()
                issue = "Pairing interrupted. Try reconnecting. If the iPhone has no key, forget it on this Mac and pair again."
            }
        }
        peer.start { [weak self, weak peer] in
            guard let self, let peer, link === peer, enabled, unlockedSession else { peer?.close(); return }
            connected = invitation == nil
            if connected { store?.prepareRecognizer() } // A call may follow within seconds.
            receive(peer)
        }
    }

    private func receive(_ peer: PhoneLink) {
        peer.read(PhoneRequest.self, limit: invitation == nil && (settings.access.camera || settings.access.documents) ? 1 << 20 : 64 << 10) { [weak self, weak peer] request in
            guard let self, let peer, link === peer, enabled, unlockedSession, let store else { peer?.close(); return }
            if invitation != nil {
                guard case .pair = request, let code = peer.confirmation,
                      let deadline, deadline > .now else { peer.close(); return }
                verification = code
                return
            }
            guard connected else { peer.close(); return }
            if case let .live(command) = request {
                liveRequest(command, from: peer, store: store)
                return
            }
            if case let .transcribe(id, route, bytes) = request {
                beginSpeech(peer, id: id, route: route, bytes: bytes, store: store)
                return
            }
            let result = store.respond(to: request)
            switch (request, result) {
            case (.send, .thread), (.receipt, .receipt(_, .some)):
                // Capture the exact ordered vault write before yielding to another turn.
                let save = store.write
                Task { [weak self, weak peer] in
                    let durable = await save?.value ?? true
                    guard let self, let peer, link === peer, unlockedSession else { return }
                    guard durable else { peer.close(); return }
                    reply(result, to: peer)
                }
            default: reply(result, to: peer)
            }
        }
    }

    private func reply(_ result: PhoneResponse, to peer: PhoneLink) {
        guard link === peer, connected, enabled else { return }
        peer.send(result) { [weak self, weak peer] in
            if let peer, self?.link === peer { self?.receive(peer) }
        }
    }

    private func liveRequest(_ command: LiveRequest, from peer: PhoneLink, store: Workspace) {
        let deliver: @MainActor (Data?) -> Void = { [weak self, weak store, weak peer] audio in
            guard let self, let store, let peer, link === peer, connected, unlockedSession else {
                peer?.close()
                return
            }
            do {
                let packet = try store.live.handle(command, pcm: audio, in: store, phone: true)
                reply(.live(packet), to: peer)
            } catch { reply(.issue(error.localizedDescription), to: peer) }
        }
        if case let .audio(count) = command.action {
            guard store.live.permitsUpload(command, count: count, in: store) else {
                reply(.issue("Check the Mac connection, memory and voice permissions."), to: peer)
                return
            }
            peer.send(PhoneResponse.audioReady(command.session)) { [weak peer] in
                peer?.readAudio(expected: count) { [weak self, weak peer] bytes in
                    if bytes.isEmpty, let self, let peer {
                        reply(.live(LivePacket(session: command.session)), to: peer)
                    } else { deliver(bytes) }
                }
            }
        } else { deliver(nil) }
    }

    private func beginSpeech(_ peer: PhoneLink, id: UUID, route: String, bytes: Int, store: Workspace) {
        let plan = store.voice.transcription.plan
        let consent = speechConsent
        let blocked = PhoneResponse.issue("Mac transcription unavailable. Check Voice and iPhone permissions on your Mac.")
        guard SpeechPCM.permits(bytes), store.phoneSpeech?.id == route else {
            reply(blocked, to: peer)
            return
        }
        guard store.acceptsCommands, !store.live.active, !store.catalog.switching,
              !store.busy, !store.voice.active, !store.voice.transcription.running else {
            reply(.issue("Mac busy. Wait for it to finish before dictating."), to: peer)
            return
        }
        func limit(_ store: Workspace) -> String? {
            store.voice.dictationLimit(pressure: store.engine.stats?.memory_pressure,
                                       thermal: store.engine.stats?.thermal_state)
        }
        if let reason = limit(store) {
            reply(.issue(reason), to: peer)
            return
        }
        peer.send(PhoneResponse.audioReady(id)) { [weak self, weak peer, weak store] in
            guard let self, let peer, let store, link === peer else { return }
            peer.readAudio(expected: bytes) { [weak self, weak peer, weak store] data in
                guard let self, let peer, let store, link === peer else { return }
                speechJob = Task { [weak self, weak store, weak peer] in
                    guard let self, let store, let peer, link === peer else { return }
                    defer { if link === peer { speechJob = nil } }
                    let result: PhoneResponse
                    guard !Task.isCancelled, consent == speechConsent, connected, unlockedSession,
                          store.phoneSpeech?.id == route, data.count == bytes, !store.busy,
                          !store.catalog.switching, !store.voice.active else {
                        reply(blocked, to: peer)
                        return
                    }
                    if let reason = limit(store) {
                        reply(.issue(reason), to: peer)
                        return
                    }
                    do {
                        let text = try await store.voice.transcription.transcribe(data, using: plan)
                        result = .transcript(id, text)
                    } catch {
                        result = .issue(limit(store) ?? "Mac transcription failed. Check the language, microphone or local service.")
                    }
                    guard link === peer, connected else { return }
                    let allowed = !Task.isCancelled && unlockedSession && consent == speechConsent &&
                        store.phoneSpeech?.id == route
                    reply(allowed ? result : blocked, to: peer)
                }
            }
        }
    }
}
