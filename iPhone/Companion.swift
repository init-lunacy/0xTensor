import Foundation
import LocalAuthentication
import Network
import Observation

/// One request in flight. Never automatically replay a send after a transport error.
@MainActor @Observable final class Companion {
    enum Phase: Equatable {
        case locked, opening, unpaired, connecting, verify(String), online, disconnected
    }

    let preferences = PhonePreferences()
    let dictation = Dictation()
    @ObservationIgnored private var resumeID: UUID?

    @ObservationIgnored private var liveReply: CheckedContinuation<LivePacket, Error>?
    @ObservationIgnored private var liveAudio: Data?
    @ObservationIgnored private var liveID: UUID?
    private(set) var controls: PhoneControls?
    private(set) var requestedModel: String?
    private(set) var phase = Phase.locked
    private(set) var recovering = false
    private(set) var revision = 0
    private(set) var offered = false
    @ObservationIgnored private var feedback: Task<Void, Never>?
    private var options: PhoneChoices { preferences.values }
    var current: PhoneIndex? { chats.first { $0.id == thread } }
    var filesOnly: Bool { turns.contains { $0.hasFiles == true } }
    private(set) var chats: [PhoneIndex] = []
    private(set) var active: UUID?
    private(set) var turns: [PhoneTurn] = []
    private(set) var thread: UUID?
    private(set) var busy = false
    private(set) var sending = false
    private(set) var loadingHistory = false
    private(set) var mine: UUID?
    var reading = false

    var issue: String?
    @ObservationIgnored private var link: PhoneLink?
    @ObservationIgnored private var refresh: Task<Void, Never>?
    @ObservationIgnored private var authenticating: LAContext?
    @ObservationIgnored private var fetching = false
    @ObservationIgnored private var waiting: [PhoneRequest] = []

    var canSend: Bool {
        phase == .online && !recovering && !checkingDelivery && reading && !sending && !busy && !loadingHistory && !filesOnly &&
        !switching && !dictation.active && (controls?.canSend ?? (revision == 3)) &&
        draft.utf8.count <= 8000 && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var canStop: Bool {
        busy && mine != nil && turns.last?.id == mine && turns.last?.state == "sending"
    }

    // MARK: - Recoverable editor state

    private var book = PhoneDrafts()
    @ObservationIgnored private var file: DraftFile?
    private(set) var saveFailed = false
    @ObservationIgnored private var suspended: (DraftFile?, PhoneDrafts)?
    private var scratch: UUID { book.scratch }
    var checkingDelivery: Bool { book.pending != nil }
    var editorVisible: Bool { phase == .online || file != nil }
    var draft: String {
        get { book.texts[thread ?? scratch] ?? "" }
        set {
            guard reading, newValue != draft else { return }
            let id = thread ?? scratch
            book.change(id, newValue)
            book.lastEditor = id
            checkpoint()
        }
    }

    var unfinished: String? { book.partial[thread ?? scratch] }
    func draftExists(_ id: UUID) -> Bool { book.texts[id] != nil || book.partial[id] != nil }

    var missingDrafts: [UUID] {
        guard phase == .online, !recovering else { return [] }
        return Set(book.texts.keys).union(book.partial.keys).subtracting(chats.map(\.id))
            .filter { $0 != scratch }.sorted { $0.uuidString < $1.uuidString }
    }
    func recover(_ id: UUID) {
        guard !sending, !dictation.active, missingDrafts.contains(id), book.pending?.source != id else { return }
        let text = DictatedText.join(book.texts[id] ?? "", book.partial.removeValue(forKey: id) ?? "")
        let spoken = book.dictated.contains(id)
        book.change(id, "")
        if spoken { book.dictated.insert(scratch) }
        book.change(scratch, DictatedText.join(book.texts[scratch] ?? "", text))
        select(nil)
    }
    func keepPartial() {
        guard !dictation.active, let text = book.partial.removeValue(forKey: thread ?? scratch) else { return }
        book.dictated.insert(thread ?? scratch)
        draft = DictatedText.join(draft, text)
    }

    func discardPartial() {
        book.partial[thread ?? scratch] = nil
        checkpoint()
    }
    @discardableResult func checkpoint() -> Bool {
        guard let file else { return true }
        do { try file.save(book); saveFailed = false; return true }
        catch { saveFailed = true; return false }
    }
    private func restore(_ key: PhoneGrant) throws {
        let storage = try DraftFile.open(pair: key.id)
        if let suspended, suspended.0?.url == storage.url {
            book = suspended.1
            self.suspended = nil
        } else { book = try storage.load() }
        file = storage
        watchWiFi()
        if let id = book.lastEditor, book.texts[id] != nil || book.partial[id] != nil {
            thread = id == scratch ? nil : id
            reading = true
        }
    }
    var vocabulary: [String: String] {
        get { book.vocabulary ?? [:] }
        set { book.vocabulary = newValue; checkpoint() }
    }
    func applySuggestion(_ text: String, original: String, source: UUID?) {
        guard reading, !sending, !dictation.active, thread == source, draft == original,
              !text.isEmpty, text.utf8.count <= 8000, controls?.assistance == true else { return }
        if book.previous == nil { book.previous = [:] }
        book.previous?[thread ?? scratch] = original
        draft = text
    }
    var hasOriginal: Bool { book.previous?[thread ?? scratch] != nil }
    func restoreOriginal() {
        guard !sending, let words = book.previous?.removeValue(forKey: thread ?? scratch) else { return }
        draft = DictatedText.join(draft, words)
    }

    // MARK: - Model and feature access

    var modelName: String {
        guard phase == .online else { return phase == .connecting ? "Connecting" : "Offline" }
        return controls?.current?.name ?? (revision < 4 ? "Local on Mac" : "Model restricted")
    }
    var switching: Bool { phase == .online && (requestedModel != nil || controls?.switching == true) }
    var allowsEffort: Bool { controls?.effort ?? (revision == 3) }
    var allowsCards: Bool { controls?.cards ?? (revision == 3) }
    var allowsHandoff: Bool { controls?.handoff ?? (revision == 3) }
    var allowsMic: Bool {
        let local = useNano || options.speechChoice == "phone" || (automaticNano && PhoneNano.installed)
        return (controls?.dictation ?? (local && book.microphoneAllowed == true)) &&
            (phase == .online || local) && !switching && !sending
    }
    var effort: PhoneChoices.Effort { allowsEffort ? options.effort : .auto }

    func pick(_ model: PhoneModel) {
        guard phase == .online, !sending, !switching, !dictation.active, controls?.canSwitch == true,
              controls?.models.contains(model) == true, model.id != controls?.current?.id else { return }
        requestedModel = model.id
        #if DEBUG && targetEnvironment(simulator)
        if link == nil, let preview = controls, CommandLine.arguments.contains("--showcase") {
            refresh = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(750)) } catch { return }
                self?.update(PhoneControls(current: model, models: preview.models,
                    canSend: true, canSwitch: true, effort: true, cards: true, dictation: true,
                    handoff: true, switching: false, problem: nil))
            }
            return
        }
        #endif
        request(.selectModel(model.id))
    }

    // MARK: - Dictation and placement

    private(set) var dictationCommits = 0

    private func commitDictation(_ text: String, destination: UUID?, prefix: String? = nil) {
        guard editorVisible, !text.isEmpty else { return }
        let id = destination ?? scratch
        book.insertTranscript(text, in: id, prefix: prefix)
        checkpoint()
        if reading, thread == destination { dictationCommits += 1 }
    }

    var speechRoute: PhoneSpeechRoute? { controls?.speech }
    var useNano: Bool { options.speechChoice == "nano" && PhoneNano.installed }
    var automaticNano: Bool { options.speechChoice == "automaticNano" }
    var offersAutomatic: Bool { PhoneNano.installed && controls?.nanoPlacement != nil }
    var useMacSpeech: Bool {
        speechRoute != nil && (options.speechChoice == speechRoute?.id || automaticNano && offersAutomatic)
    }
    var speechSelection: String {
        if automaticNano { return "automaticNano" }
        if chooseSpeech { return "ask" }
        if useNano { return "nano" }
        return useMacSpeech ? "mac" : "phone"
    }
    private var chooseNanoHere: Bool {
        if useNano { return true }
        guard automaticNano, PhoneNano.installed else { return false }
        guard phase == .online, let raw = controls?.nanoPlacement else { return true }
        return VoicePlacement.current(goal: .init(rawValue: raw) ?? .automatic,
            macPressure: controls?.macWarning == true, nano: true, phonon: false).input
    }
    var chooseSpeech: Bool {
        guard let choice = options.speechChoice else { return speechRoute != nil }
        return !(automaticNano && PhoneNano.installed) && !useNano && choice != "phone" && choice != speechRoute?.id
    }

    func retryUpload() {
        if dictation.localNano { dictation.retryNano(); return }
        guard phase == .online, useMacSpeech, let route = speechRoute else { return }
        dictation.retryUpload(route: route.id) { request(.transcribe(id: $0, route: route.id, bytes: $1)) }
    }

    func dictate(ticket: UUID? = nil, prefix: String? = nil) {
        guard allowsMic, !dictation.active, (phase == .online || !useMacSpeech || automaticNano), reading, !chooseSpeech else { return }
        let destination = thread
        let receive: @MainActor (String) -> Void = { [weak self] text in
            guard let self else { return }
            commitDictation(text, destination: destination, prefix: prefix)
            if let ticket, ticket == controls?.microphone, phase == .online {
                request(.transfer(.init(kind: .microphone, thread: nil, text: text, ticket: ticket, dictated: true)))
            }
        }
        guard unfinished == nil else { issue = "Review the interrupted dictation first."; return }
        dictation.savePreview = { [weak self] text in
            guard let self, !text.isEmpty else { return }
            book.partial[destination ?? scratch] = text
            checkpoint()
        }
        if chooseNanoHere { dictation.startNano(receive: receive); return }
        guard useMacSpeech, let route = speechRoute else { dictation.start(receive: receive); return }
        dictation.startCapture(route: route.id, name: route.name, send: { [weak self] id, count in
            guard let self, useMacSpeech, speechRoute == route else {
                self?.dictation.cancel()
                return
            }
            guard link != nil else { return }
            request(.transcribe(id: id, route: route.id, bytes: count))
        }, receive: receive)
    }

    private func update(_ snapshot: PhoneControls?) {
        guard let snapshot else { return }
        if controls != snapshot { controls = snapshot }
        if book.microphoneAllowed != snapshot.dictation {
            book.microphoneAllowed = snapshot.dictation
            checkpoint()
        }
        if !snapshot.dictation ||
            (!dictation.localNano && dictation.macRoute != nil && dictation.macRoute != snapshot.speech?.id) {
            dictation.cancel()
            Task { await PhoneNano.shared.release() }
        }
        if !snapshot.switching, let requestedModel {
            if snapshot.current?.id != requestedModel {
                issue = snapshot.problem ?? "The Mac couldn’t switch models. Check its model library."
            }
            self.requestedModel = nil
        }
    }
    // MARK: - Authentication, disconnection and recovery

    @ObservationIgnored private var wifi: NWPathMonitor?
    private func watchWiFi() {
        guard options.reconnect, file != nil, wifi == nil else { return }
        let observer = NWPathMonitor(requiredInterfaceType: .wifi)
        wifi = observer
        observer.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in
                guard let self, self.phase == .disconnected, self.options.reconnect else { return }
                self.reconnect()
            }
        }
        observer.start(queue: .main)
    }
    @ObservationIgnored private var recoveryDeadline: ContinuousClock.Instant?

    func reconnect() {
        guard phase == .disconnected, file != nil else { return }
        recoveryDeadline = nil
        if let key = try? DeviceCredential.load(), file?.url.lastPathComponent == key.id.uuidString {
            recovering = true
            connect(key)
        }
        else { lock() }
    }

    private func dropTransport() {
        refresh?.cancel()
        link = nil
        waiting.removeAll()
        fetching = false
        liveReply?.resume(throwing: LiveFailure("Connection closed."))
        liveReply = nil
        liveID = nil
        liveAudio = nil
        requestedModel = nil
        sending = false
        loadingHistory = false
        busy = false
        if dictation.macRoute != nil && !dictation.localNano { dictation.interrupted() }
    }

    func lock() {
        liveReply?.resume(throwing: LiveFailure("Connection closed."))
        liveReply = nil
        liveAudio = nil
        liveID = nil
        dictation.cancel()
        Task { await PhoneNano.shared.release() }
        if saveFailed && !checkpoint() {
            // Keep unsaved edits masked in memory until the next authentication.
            suspended = (file, book)
        }
        wifi?.cancel()
        wifi = nil
        file = nil
        book = PhoneDrafts()
        recoveryDeadline = nil
        requestedModel = nil
        controls = nil
        feedback?.cancel()
        recovering = false
        offered = false
        busy = false
        revision = 0
        if !options.resume { resumeID = nil }
        authenticating?.invalidate()
        authenticating = nil
        refresh?.cancel()
        link?.closed = nil
        link?.close()
        link = nil
        fetching = false
        waiting.removeAll()
        sending = false
        reading = false
        loadingHistory = false
        turns = []
        chats = []
        active = nil
        thread = nil
        issue = nil
        phase = .locked
    }

    func unlock() async {
        guard phase == .locked || phase == .disconnected else { return }
        phase = .opening
        let auth = LAContext()
        authenticating = auth
        do {
            let granted = try await auth.evaluatePolicy(.deviceOwnerAuthentication,
                localizedReason: "Open the private connection to your Mac")
            guard authenticating === auth, granted else { return }
            if let key = try DeviceCredential.load() {
                do { try restore(key) } catch {
                    phase = .locked
                    issue = "Can’t open protected drafts. Unlock and try again."
                    return
                }
                connect(key)
            }
            else { phase = .unpaired }
        } catch {
            guard authenticating === auth else { return }
            phase = .locked
            issue = "Unlock with your device passcode or biometrics to continue."
        }
    }

    func transferScan(kind: PhoneTransfer.Kind, words: String, jpeg: Data?) {
        guard phase == .online, reading, !sending, !dictation.active, liveID == nil else { return }
        if !words.isEmpty {
            draft = DictatedText.join(draft, words)
            guard !saveFailed else { return }
        }
        request(.transfer(.init(kind: kind, thread: thread, text: words, jpeg: jpeg)))
    }

    func offerDraft() {
        guard phase == .online, !sending, !dictation.active, controls?.draftHandoff == true,
              !draft.isEmpty, draft.utf8.count <= 8000 else { return }
        request(.transfer(.init(kind: .draft, thread: thread, text: draft, dictated: book.dictated.contains(thread ?? scratch))))
    }

    func offer() {
        guard let thread, !sending, !loadingHistory, allowsHandoff, !switching else { return }
        request(.offer(thread))
    }

    func forget() {
        lock()
        resumeID = nil
        mine = nil
        do {
            if let key = try DeviceCredential.load() { try DraftFile.forget(pair: key.id) }
            suspended = nil
            try DeviceCredential.remove()
        }
        catch { issue = "Couldn’t remove pairing. Unlock and try again." }
    }

    func pair(_ invitation: String) {
        guard phase == .unpaired, let key = PhoneGrant(invitation: invitation) else {
            issue = "Scan the pairing code in 0xTensor on your Mac."
            return
        }
        connect(key, pairing: true)
    }

    private func connect(_ key: PhoneGrant, pairing: Bool = false, endpoint: NWEndpoint? = nil) {
        issue = nil
        phase = .connecting
        var targets: [NWEndpoint] = []
        if let endpoint {
            targets = [endpoint]
        } else {
            let nearby = key.route?.nearbyEndpoint
            if let nearby { targets.append(nearby) }
            targets.append(.service(name: key.name, type: PhoneGrant.service, domain: "local.", interface: nil))
            // The new listener can take a moment to bind after Mac approval.
            if let nearby { targets.append(nearby) }
        }
        dial(pairing: pairing, key: key, targets: targets[...], wifi: endpoint == nil)
    }

    private func dial(pairing: Bool, key: PhoneGrant, targets: ArraySlice<NWEndpoint>, wifi: Bool) {
        guard let target = targets.first, phase == .connecting else { return }
        let params = key.parameters()
        if wifi { params.requiredInterfaceType = .wifi }
        let peer = PhoneLink(NWConnection(to: target, using: params))
        link = peer
        peer.closed = { [weak self, weak peer] in
            guard let self, let peer, link === peer else { return }
            // Retry discovery only. A connected peer may have accepted a message.
            if !peer.established, targets.count > 1, phase == .connecting {
                refresh = Task { [weak self, weak peer] in
                    do { try await Task.sleep(for: .milliseconds(420)) } catch { return }
                    guard let self, let peer, link === peer else { return }
                    dial(pairing: pairing, key: key, targets: targets.dropFirst(), wifi: wifi)
                }
                return
            }
            let uncertain = sending
            // A Mac restart can outlast a single transport attempt. Keep the
            // authenticated recovery window bounded and never replay a send.
            let limit = recoveryDeadline ?? ContinuousClock.now.advanced(by: .seconds(120))
            let retry = !pairing && (phase == .online || recovering) && limit > .now &&
                options.reconnect && !peer.localNetworkDenied
            let delay = recovering ? 3500 : 650
            if pairing { lock() } else { dropTransport() }
            if retry {
                recoveryDeadline = limit
                recovering = true
                phase = .connecting
                refresh = Task { [weak self] in
                    do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                    guard let self, recovering, phase == .connecting else { return }
                    connect(key, endpoint: wifi ? nil : target)
                }
                return
            }
            recovering = false
            phase = pairing ? .unpaired : .disconnected
            if uncertain {
                issue = "Reconnect and check the chat before sending again."
            } else if peer.localNetworkDenied {
                issue = "Allow 0xTensor in Settings → Privacy & Security → Local Network, then try again."
            } else if pairing && peer.established {
                issue = "Approval ended. Enable sharing again on the Mac and scan a fresh code."
            } else if case .tls = peer.networkError {
                issue = pairing ? "The secure connection failed. Scan a new code on your Mac." :
                    "The Mac could not verify this pairing. Check that you’re using the paired Mac."
            } else if pairing {
                issue = "Couldn’t reach the Mac. Check Local Network access on both devices, use the same Wi-Fi and scan a fresh code."
            } else {
                issue = "On the Mac, open Settings → iPhone and enable sharing. Check Wi-Fi and Local Network access."
            }
        }
        peer.start(seconds: targets.count > 1 ? 6 : 12) { [weak self, weak peer] in
            guard let self, let peer, link === peer else { return }
            if pairing {
                guard let code = peer.confirmation else { peer.close(); return }
                phase = .verify(code)
                request(.pair)
            } else {
                phase = .online
                recovering = true
                request(.list)
            }
        }
    }

    // MARK: - Conversation commands

    private var wantsPreviews: Bool { revision >= 5 && options.historyPreviews && !reading }

    func changePreviews() {
        if !options.historyPreviews {
            for i in chats.indices { chats[i].preview = nil }
        }
        if phase == .online && !reading && !switching && !fetching {
            request(wantsPreviews ? .listWithPreviews : .list)
        }
    }

    /// Navigation cannot interrupt a live turn, replace an editor or submit a draft.
    func open(_ entry: PhoneEntry.Destination) {
        guard phase == .online, !recovering, !sending, !checkingDelivery, !switching,
              !dictation.active, liveID == nil, !saveFailed, !loadingHistory else { return }
        if reading && (!draft.isEmpty || unfinished != nil) { return }
        switch entry {
        case .draft:
            if !reading || thread != nil { select(nil) }
        case .resume:
            guard !reading else { return }
            let recent = [resumeID, book.lastEditor, active].compactMap { $0 }
                .first { id in chats.contains { $0.id == id } }
            select(recent ?? chats.first?.id)
        }
    }

    func select(_ id: UUID?) {
        guard !sending else { return }
        if phase == .online { refresh?.cancel() }
        if dictation.state == .recording { dictation.finish() }
        thread = id
        book.lastEditor = id ?? scratch
        checkpoint()
        offered = false
        turns = []
        resumeID = id
        reading = true
        loadingHistory = id != nil && phase == .online
        if let id { request(.read(id)) } else { request(.list) }
    }

    func back() {
        guard !sending else { return }
        if dictation.state == .recording { dictation.finish() }
        offered = false
        resumeID = nil
        reading = false
        loadingHistory = false
        turns = []
        thread = nil
        request(wantsPreviews ? .listWithPreviews : .list)
    }

    func send() {
        guard canSend else { return }
        sending = true
        let id = UUID()
        book.pending = .init(id: id, source: thread ?? scratch, text: draft)
        guard checkpoint() else { book.pending = nil; sending = false; return }
        let settings = PhoneOptions(effort: effort.rawValue, cards: allowsCards && options.cards,
                                    model: controls?.current?.id, dictated: book.dictated.contains(thread ?? scratch))
        request(.send(thread: thread, after: turns.last?.id, id: id, text: draft,
                      options: revision >= 3 ? settings : nil))
    }

    func stop() {
        guard let thread, let mine, turns.last?.id == mine else { return }
        request(.stop(thread: thread, id: mine))
    }

    // MARK: - Ordered transport

    // Only the latest navigation matters. Preserve each explicit edit, offer
    // and audio transaction in order until its own response arrives.
    private func enqueue(_ item: PhoneRequest) {
        waiting.removeAll {
            switch $0 {
            case .follow, .listWithPreviews, .read, .controls: true
            default: false
            }
        }
        waiting.append(item)
    }

    private func pairingRequest(_ item: PhoneRequest) -> Bool {
        if case .pair = item { return true }
        return false
    }

    private func request(_ item: PhoneRequest) {
        guard phase == .online || pairingRequest(item), let peer = link else { return }
        refresh?.cancel()
        guard !fetching else { enqueue(item); return }
        fetching = true
        peer.send(item) { [weak self, weak peer] in
            let timeout = if case .pair = item { 95 } else { 12 }
            peer?.read(PhoneResponse.self, limit: 4 << 20, seconds: timeout) { [weak self, weak peer] reply in
                guard let self, let peer, link === peer else { return }
                if case .live(let request) = item, case .audioReady(let token) = reply {
                    guard token == request.session, case .audio(let count) = request.action,
                          liveID == token else { peer.close(); return }
                    let data = liveAudio.flatMap { $0.count == count ? $0 : nil } ?? Data()
                    liveAudio = nil
                    peer.sendAudio(data) { [weak self, weak peer] in
                        peer?.read(PhoneResponse.self, limit: 4 << 20) { [weak self, weak peer] final in
                            guard let self, let peer, link === peer else { return }
                            complete(final, for: item, from: peer)
                        }
                    }
                    return
                }
                if case let .transcribe(id, route, count) = item,
                   case let .audioReady(approved) = reply {
                    guard id == approved else { peer.close(); return }
                    let data = useMacSpeech && speechRoute?.id == route ? dictation.takeAudio(id: id) : nil
                    peer.sendAudio(data.flatMap { $0.count == count ? $0 : nil } ?? Data()) { [weak self, weak peer] in
                        peer?.read(PhoneResponse.self, limit: 128 << 10, seconds: 85) { [weak self, weak peer] final in
                            guard let self, let peer, link === peer else { return }
                            complete(final, for: item, from: peer)
                        }
                    }
                    return
                }
                complete(reply, for: item, from: peer)
            }
        }
    }

    private func complete(_ reply: PhoneResponse, for item: PhoneRequest, from peer: PhoneLink) {
        fetching = false
        if case .live(let command) = item {
            let waiting = liveReply
            liveReply = nil
            liveAudio = nil
            switch reply {
            case .live(let value) where value.session == command.session:
                if let id = value.thread { thread = id; resumeID = id }
                waiting?.resume(returning: value)
            case .issue(let text): waiting?.resume(throwing: LiveFailure(text))
            default: waiting?.resume(throwing: LiveFailure("Invalid voice response."))
            }
            if case .end = command.action {
                liveID = nil
                if let thread, reading { request(.read(thread)) } else { schedule() }
            } else if case .open = command.action, case .issue = reply {
                liveID = nil
                schedule()
            }
            return
        }
        if case let .transcribe(id, route, _) = item {
            switch reply {
            case let .transcript(owner, text) where owner == id && route == speechRoute?.id && useMacSpeech:
                dictation.resolve(id, text: text)
            case let .issue(reason): dictation.resolve(id, error: reason)
            default: dictation.resolve(id, error: "Transcription was cancelled.")
            }
            if !waiting.isEmpty { request(waiting.removeFirst()) }
            else { schedule() }
            return
        }
        if !waiting.isEmpty {
            switch item {
            case .send, .receipt, .selectModel, .transfer, .offer:
                handle(reply, for: item, from: peer)
            case .list where recovering:
                if case .index(_, _, let version, let snapshot) = reply {
                    revision = version ?? 0
                    update(snapshot)
                    recovering = false
                }
            default: break
            }
            if !fetching, !waiting.isEmpty { request(waiting.removeFirst()) }
            return
        }
        handle(reply, for: item, from: peer)
    }

    private func handle(_ reply: PhoneResponse, for item: PhoneRequest, from peer: PhoneLink) {
        switch reply {
        case .audioReady, .transcript, .live: peer.close(); return
        case .paired(let grant):
            guard case .verify = phase, grant.secret.count == 32 else { peer.close(); return }
            peer.closed = nil
            peer.close()
            do {
                try DeviceCredential.save(grant)
                try restore(grant)
                connect(grant)
            } catch {
                lock()
                issue = "Set a device passcode. Forget the iPhone on your Mac, then pair again."
            }
            return
        case .receipt(let id, let destination):
            guard case .receipt(id) = item, let sent = book.pending, sent.id == id else { peer.close(); return }
            if let destination {
                guard book.confirm(id, thread: destination) else { peer.close(); return }
                mine = id
                if reading, (thread ?? scratch) == sent.source, draft.isEmpty { thread = destination }
            } else {
                book.missingReceipt()
                issue = "The Mac didn’t find that message. Review your draft before sending."
            }
            checkpoint()
            if reading, let thread { request(.read(thread)); return }
        case .offered:
            offered = true
            feedback?.cancel()
            feedback = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                self?.offered = false
            }
        case .controls(let snapshot):
            update(snapshot)
        case .index(let entries, let current, let version, let snapshot):
            update(snapshot)
            recoveryDeadline = nil
            if recovering { recovering = false }
            if revision != (version ?? 0) { revision = version ?? 0 }
            var visible = entries
            if !options.historyPreviews {
                for i in visible.indices { visible[i].preview = nil }
            }
            if chats != visible { chats = visible }
            if active != current { active = current }
            if !sending, let sent = book.pending {
                if snapshot?.receipts == true { request(.receipt(sent.id)); return }
                issue = "Update the Mac to check delivery. Your draft is still here."
            }
            if reading, let thread {
                if entries.contains(where: { $0.id == thread }) { request(.read(thread)); return }
                back()
                return
            }
            if !reading, let resumeID, entries.contains(where: { $0.id == resumeID }) {
                select(resumeID)
                return
            }
            if case .list = item, wantsPreviews {
                request(.listWithPreviews)
                return
            }
        case .thread(let id, let messages, let occupied, let snapshot):
            update(snapshot)
            if case .read = item, !reading || thread != id { schedule(); return }
            if case .follow = item, !reading || thread != id { schedule(); return }
            if case .send(_, _, let owner, _, _) = item {
                guard messages.contains(where: { $0.id == owner }), book.confirm(owner, thread: id)
                else { peer.close(); return }
                checkpoint()
                mine = owner
                sending = false
            }
            loadingHistory = false
            busy = occupied
            thread = id
            resumeID = id
            turns = messages
        case .suffix(let delta, let state, let occupied, let work, let speed, let snapshot):
            update(snapshot)
            guard let i = turns.indices.last else { peer.close(); return }
            if turns[i].work != work { turns[i].work = work }
            if turns[i].speed != speed { turns[i].speed = speed }
            if !delta.isEmpty { turns[i].answer += delta }
            if turns[i].state != state { turns[i].state = state }
            if busy != occupied { busy = occupied }
        case .issue(let message):
            if case .send = item { book.missingReceipt(); checkpoint() }
            requestedModel = nil
            sending = false
            issue = message
            if case .follow = item { back(); return }
            if case .read = item { back(); return }
        }
        schedule()
    }

    private func schedule() {
        guard liveID == nil else { return }
        let interval = switching ? 600 : turns.last?.state == "sending" ? 140 : 1800
        refresh = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(interval)) } catch { return }
            guard let self, phase == .online else { return }
            if switching { request(.controls); return }
            if checkingDelivery && !sending && controls?.receipts == true, let sent = book.pending {
                request(.receipt(sent.id))
                return
            }
            if let thread, let last = turns.last {
                request(.follow(thread: thread, last: last.id, bytes: last.answer.utf8.count, state: last.state))
            } else if let thread { request(.read(thread)) }
            else { request(wantsPreviews ? .listWithPreviews : .list) }
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    // MARK: - Simulator checks

    var testLinkState: String { link.map { String(describing: $0.connection.state) } ?? "offline" }
    func simulateRecovery(file: DraftFile, grant: PhoneGrant, port: NWEndpoint.Port) throws {
        self.file = file
        book = try file.load()
        connect(grant, endpoint: .hostPort(host: "127.0.0.1", port: port))
    }

    func pairingPreview(verify: Bool) {
        phase = verify ? .verify("042507") : .unpaired
    }

    func showcase(listing: Bool = false) {
        let sample = PhoneIndex(id: UUID(), title: "Studio benchmarks", updated: Date(), pinned: true)
        active = sample.id
        chats = [sample]
        phase = .online
        revision = 5
        let base = PhoneModel(id: "focus", name: "Max Plus")
        controls = .init(current: base, models: [base, .init(id: "imprint", name: "Swift Imprint")],
                         canSend: true, canSwitch: true, effort: true, cards: true, dictation: true,
                         handoff: true, switching: false, problem: nil)
        controls?.liveVoice = true
        controls?.speech = .init(id: "demo", name: "Cohere Transcribe 2 Nano", localAPI: false)
        if CommandLine.arguments.contains("--library") {
            preferences.values.historyPreviews = true
            chats[0].preview = "Compare all three runs and chart the top speeds."
            chats += [
                .init(id: UUID(), title: "A quiet weekend", updated: .now, pinned: true,
                      preview: "Which trails stay shady in the afternoon?"),
                .init(id: UUID(), title: "Swift concurrency", updated: .now,
                      preview: "What changes if the task gets cancelled before the network response comes back?"),
                .init(id: UUID(), title: "Notes on the night sky", updated: .now.addingTimeInterval(-86400),
                      preview: "When can I see the next meteor shower?")
            ]
            return
        }
        thread = sample.id
        reading = true
        let answer = """
        **Swift** had the fastest run. Here’s the comparison across three workloads.

        ```max-ui
        {"version":1,"title":"Throughput","items":[{"id":"plot","type":"chart","unit":"tokens/s","points":[{"label":"Text","value":84},{"label":"Table","value":73},{"label":"Swift","value":112}]}]}
        ```
        """
        let code = """
        ## A safe default

        Keep **local history** on the Mac and return only the requested value.

        ```swift
        let title = chat.title
        let count = chat.turns.count
        ```

        - Keep drafts private
        - Confirm before opening a link
        """
        turns = [PhoneTurn(id: UUID(), question: listing ? "Show a Swift example." : "Compare the three runs.",
                           answer: listing ? code : answer, state: "complete", speed: 112)]
    }

    func voiceFixture() async {
        let destination = thread
        draft = "For the next run,"
        let spoken = "compare both models on my Mac and show me where the extra time goes."
        dictation.fixture("", state: .preparing)
        try? await Task.sleep(for: .milliseconds(650))
        for words in ["compare both", "compare both modes", "compare both models on my Mac", spoken] {
            dictation.fixture(words, state: .recording)
            let samples: [Float] = [0, 0.003, 0.02, 0.15, 0.05, 0.004, 0, 0.01, 0.23, 0.18, 0.009, 0.002, 0, 0, 0]
            for i in 0..<(words == spoken ? 55 : 15) {
                guard !Task.isCancelled else { return }
                dictation.fixtureAmplitude(samples[i % samples.count])
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        dictation.fixture(spoken, state: .finishing)
        try? await Task.sleep(for: .milliseconds(900))
        commitDictation(spoken, destination: destination)
        dictation.cancel()
        precondition(draft == "For the next run, " + spoken && dictationCommits == 1)
        let committed = draft
        commitDictation("wrong chat", destination: UUID())
        precondition(draft == committed && dictationCommits == 1)
        precondition(DictatedText.join("first\n", "second") == "first\nsecond")
        precondition(DictatedText.join("", "one") == "one")
        precondition(DictatedText.split("two modes", "two models") == ("two mode", "ls"))
    }

    func simulate() async {
        let path = URL.documentsDirectory.appending(path: "fixture")
        guard let data = try? String(contentsOf: path, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: path)
        let fields = data.split(separator: " ")
        guard fields.count == 2, let grant = PhoneGrant(invitation: String(fields[0])),
              let port = NWEndpoint.Port(String(fields[1])) else { return }
        connect(grant, endpoint: .hostPort(host: "127.0.0.1", port: port))
        for _ in 0..<160 where chats.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
        guard let first = chats.first(where: { $0.id == active }) else { return }
        markFixture("index")
        try? await Task.sleep(for: .seconds(4))
        select(first.id)
        markFixture("read")
        for _ in 0..<100 where turns.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
        guard !turns.isEmpty else { markFixture("noTurns"); return }
        markFixture("history")
        if CommandLine.arguments.contains("--live-probe") {
            do {
                guard let route = speechRoute, let model = controls?.current else { throw LiveFailure("Voice unavailable") }
                let pcm = try Data(contentsOf: URL.documentsDirectory.appending(path: "synthetic.pcm"))
                var gate = TurnDetector()
                let events = gate.feed(pcm + Data(repeating: 0, count: 32000), replying: false)
                guard let captured = events.compactMap({ event -> Data? in
                    if case .phrase(let bytes) = event { return bytes }
                    return nil
                }).first else { throw LiveFailure("No endpoint") }
                let id = UUID()
                func exchangeLive(_ action: LiveRequest.Action, _ data: Data? = nil) async throws -> LivePacket {
                    try await exchange(LiveRequest(session: id, action: action), pcm: data)
                }
                _ = try await exchangeLive(.open(thread: thread, last: turns.last?.id, model: model.id,
                                                  route: route.id, voice: .phonon))
                markFixture("opened")
                _ = try await exchangeLive(.audio(captured.count), captured)
                _ = try await exchangeLive(.interrupt)
                markFixture("cut")
                try await Task.sleep(for: .milliseconds(300))
                _ = try await exchangeLive(.audio(captured.count), captured)
                markFixture("sent")
                for _ in 0..<750 {
                    try await Task.sleep(for: .milliseconds(80))
                    let packet = try await exchangeLive(.poll(receive: true))
                    if let notice = packet.notice { throw LiveFailure(notice) }
                    if let bytes = packet.pcm {
                        guard packet.answer.contains("42"), bytes.count > 8000, bytes.contains(where: { $0 > 0 }) else {
                            throw LiveFailure("Invalid reply or audio")
                        }
                        markFixture("spoken")
                        _ = try await exchangeLive(.end)
                        markFixture("complete")
                        return
                    }
                }
            } catch { markFixture("failed"); print("Live fixture",error.localizedDescription) }
            return
        }
        if CommandLine.arguments.contains("--speech") {
            guard let route = speechRoute, !route.localAPI else { return }
            let speech = URL.documentsDirectory.appending(path: "synthetic.pcm")
            guard let pcm = try? Data(contentsOf: speech) else { return }
            try? FileManager.default.removeItem(at: speech)
            preferences.values.speechChoice = route.id
            let id = dictation.fixtureUpload(route: route.id, data: pcm) { [weak self] words in
                self?.commitDictation(words, destination: first.id)
            }
            request(.transcribe(id: id, route: route.id, bytes: pcm.count))
            for _ in 0..<700 where dictation.active { try? await Task.sleep(for: .milliseconds(50)) }
            guard draft.contains("Max Plus"), draft.contains("Swift Imprint"), !sending else {
                markFixture("speechFailed")
                return
            }
            markFixture("speech")
            draft = ""
        }
        draft = "Draft stays on this phone"
        back()
        select(first.id)
        for _ in 0..<100 where loadingHistory { try? await Task.sleep(for: .milliseconds(50)) }
        guard draft == "Draft stays on this phone", !loadingHistory else { return }
        markFixture("draft")
        draft = "What is the sum of 18 and 24? Explain it in two short sentences."
        send()
        markFixture(sending ? "sent" : "busy")
        for _ in 0..<200 where sending { try? await Task.sleep(for: .milliseconds(25)) }
        guard mine != nil, turns.last?.id == mine else { return }
        try? await Task.sleep(for: .milliseconds(550))
        link?.close()
        guard recovering else { return }
        for _ in 0..<240 where recovering || loadingHistory || thread != first.id {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard thread == first.id, turns.last?.id == mine else { return }
        markFixture("resumed")
        offer()
        for _ in 0..<200 where !offered { try? await Task.sleep(for: .milliseconds(25)) }
        guard offered else { return }
        markFixture("handoff")
        for _ in 0..<600 where turns.last?.id != mine || mine == nil || turns.last?.state == "sending" {
            try? await Task.sleep(for: .milliseconds(100))
        }
        if turns.last?.state == "complete", turns.last?.answer.contains("42") == true {
            markFixture("complete")
        }
    }

    private func markFixture(_ stage: String) {
        try? Data().write(to: URL.documentsDirectory.appending(path: "test-" + stage))
    }
    #endif
}

extension Companion: LiveTransport {
    func discardUnsentAudio(session: UUID) {
        if liveID == session { liveAudio = nil }
    }

    func exchange(_ command: LiveRequest, pcm: Data?) async throws -> LivePacket {
        guard phase == .online, link != nil, liveReply == nil,
              liveID == nil || liveID == command.session else {
            throw LiveFailure("Reconnect to your Mac to start voice.")
        }
        if case .open = command.action {
            guard controls?.liveVoice == true, !sending, !busy, !loadingHistory,
                  !dictation.active, reading, waiting.isEmpty else { throw LiveFailure("Finish the current task first.") }
            refresh?.cancel()
            liveID = command.session
        }
        guard liveID == command.session else { throw LiveFailure("Voice session closed.") }
        return try await withCheckedThrowingContinuation { continuation in
            liveReply = continuation
            liveAudio = pcm
            request(.live(command))
        }
    }
}
