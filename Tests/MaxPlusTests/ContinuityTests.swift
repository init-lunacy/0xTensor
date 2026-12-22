#if DEBUG
import CryptoKit
import Foundation
import Network
import Testing
@testable import MaxPlus

@Test func openCodeRequiresAnUnambiguousStandaloneFence() {
    let marker = String(repeating: String(UnicodeScalar(96)), count: 3)
    let source = marker + "swift\nlet x = 8\n"
    #expect(WidgetStream.openListing(source)?.code == "let x = 8\n")
    #expect(WidgetStream.openListing("~~~swift\nlet x = 8")?.language == "swift")
    #expect(WidgetStream.openListing("~~~swift\nlet x = 8\n~~~") == nil)
    for input in [marker + "swift", "Intro\n" + source, source + marker, marker + "max-ui\n{}",
                  marker + "max\n" + marker, marker + "swift info\nitem"] {
        #expect(WidgetStream.openListing(input) == nil)
    }
}

@Test func invitationIsStrictAndFresh() {
    let grant = PhoneGrant()
    #expect(PhoneGrant(invitation: grant.invitation) == grant)
    #expect(PhoneGrant() != grant)
    #expect(PhoneGrant(invitation: grant.invitation + "x") == nil)
    #expect(PhoneGrant(invitation: "https://" + grant.invitation) == nil)
}

@Test func privatePairingRouteNeverExpandsDiscovery() throws {
    let grant = PhoneGrant()
    let routed = grant.invitation + "|192.168.4.5:52221"
    let parsed = try #require(PhoneGrant(invitation: routed))
    #expect(parsed.id == grant.id && parsed.secret == grant.secret)
    #expect(parsed.invitation == routed)
    #expect(try JSONDecoder().decode(PhoneGrant.self, from: JSONEncoder().encode(parsed)) == parsed)
    for invalid in ["127.0.0.1:50100", "8.8.8.8:50100", "10.0.0.3:8863", "172.32.0.1:50123",
                    "192.168.1.2:49152|", "host.local:50100", "10.1.1.2:65536", "10.0.0.2:0"] {
        #expect(PhoneGrant(invitation: grant.invitation + "|" + invalid) == nil)
    }
    let ip = Data([192, 168, 4, 5]), mask = Data([255, 255, 255, 0])
    #expect(LocalRoute.sameSubnet(ip, Data([192,168,4,30]), mask: mask))
    #expect(!LocalRoute.sameSubnet(ip, Data([192,168,5,30]), mask: mask))
    #expect(!LocalRoute.sameSubnet(ip, ip, mask: mask))
    #expect(!LocalRoute.sameSubnet(ip, Data([192,168,4,30]), mask: Data(repeating:0, count:4)))
}

@MainActor private func fixtureStore(phone: PhoneHost = PhoneHost()) -> Workspace {
    let scratch = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let store = Workspace(vault: Vault(folder: scratch, key: SymmetricKey(size: .bits256)),
                          selections: SelectionStore(url: scratch.appending(path: "Selection.json")), phone: phone)
    store.locked = false
    store.ready = true
    store.engine.previewReady()
    let chat = ThreadRecord(title: "Visible", turns: [
        Turn(question: "hello", mode: .local, effort: .auto, answer: "world", thought: "PRIVATE",
             actions: ["PRIVATE"], state: .complete)])
    let other = ThreadRecord(title: "PRIVATE")
    store.temporaryID = other.id
    store.loadHistory(Library(chats: [chat, other], notes: ["PRIVATE"]))
    store.selection = chat.id
    store.draft = Draft(text: "PRIVATE")
    return store
}

@MainActor @Test func phoneCannotOfferCallsBeforeTheModelIsReady() {
    let store = fixtureStore()
    #expect(store.readyForModel)
    store.engine.stop()
    #expect(!store.readyForModel)
    #expect(store.phoneControls.liveVoice == false)
    #expect(!store.phoneControls.canSend)
    store.engine.previewReady()
    #expect(store.readyForModel)
    store.locked = true
    #expect(!store.readyForModel)
    #expect(store.phoneControls.liveVoice == false)
}

@MainActor @Test func draftOfferChecksAuthorityAgainAtAcceptance() throws {
    let domain = "transfer-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: domain))
    defer { defaults.removePersistentDomain(forName: domain) }
    let phone = PhoneHost(defaults: defaults)
    let store = fixtureStore(phone: phone)
    let chat = try #require(store.current)
    let id = try #require(chat.turns.first?.id)
    guard case .receipt(id, chat.id) = store.respond(to: .receipt(id)),
          case .receipt(_, nil) = store.respond(to: .receipt(UUID())) else {
        Issue.record("Receipt mismatch"); return
    }
    var offer = PhoneTransfer(kind: .draft, thread: chat.id, text: "iPhone draft")
    guard case .offered = store.respond(to: .transfer(offer)) else { Issue.record("Offer failed"); return }
    #expect(store.draft.text == "PRIVATE")
    phone.settings.access.handoff = false
    store.acceptDraft()
    #expect(store.draft.text == "PRIVATE")
    phone.settings.access.handoff = true
    store.acceptDraft()
    store.acceptDraft()
    #expect(store.draft.text == "PRIVATE\niPhone draft")
    let token = UUID()
    store.microphoneDestination = chat.id
    store.microphoneTicket = token
    let mic = PhoneTransfer(kind: .microphone, thread: nil, text: "local", ticket: token, dictated: true)
    guard case .offered = store.respond(to: .transfer(mic)),
          case .issue = store.respond(to: .transfer(mic)) else { Issue.record("Mic replay"); return }
    #expect(store.draft.text == "PRIVATE\niPhone draft\nlocal")
    offer.jpeg = Data([1,2])
    for item in [offer, PhoneTransfer(kind: .camera, thread: nil, text: "hi"),
                 PhoneTransfer(kind: .document, thread: nil, text: "scan"),
                 PhoneTransfer(kind: .draft, thread: store.temporaryID, text: "no")] {
        guard case .issue = store.respond(to: .transfer(item)) else { Issue.record("Unexpected grant"); return }
    }
    store.lock()
}

@MainActor @Test func phoneBoundariesAndConflicts() throws {
    let store = fixtureStore()
    let chat = try #require(store.current)
    let last = try #require(chat.turns.last)
    let tmp = try #require(store.temporaryID)
    guard case .index(let compact, _, 5, _) = store.respond(to: .list),
          case .index(let expanded, _, 5, _) = store.respond(to: .listWithPreviews) else {
        Issue.record("Missing chat indexes")
        return
    }
    #expect(compact.count == 1 && compact.first?.preview == nil)
    #expect(expanded.compactMap(\.preview) == ["hello"])
    for req in [PhoneRequest.list, .listWithPreviews, .read(chat.id)] {
        let data = try JSONEncoder().encode(store.respond(to: req))
        #expect(!String(decoding: data, as: UTF8.self).contains("PRIVATE"))
    }
    guard case .suffix("ld", _, _, _, _, _) = store.respond(to: .follow(thread: chat.id, last: last.id, bytes: 3, state: "complete")) else {
        Issue.record("Expected incremental text")
        return
    }
    for req in [PhoneRequest.read(tmp), .stop(thread: chat.id, id: last.id),
                .send(thread: tmp, after: nil, id: UUID(), text: "q"),
                .send(thread: chat.id, after: UUID(), id: UUID(), text: "q"),
                .send(thread: nil, after: nil, id: last.id, text: "q"),
                .send(thread: nil, after: nil, id: UUID(), text: String(repeating: "a", count: 8001))] {
        guard case .issue = store.respond(to: req) else { Issue.record("Expected refusal"); return }
    }
    #expect(store.current?.id == chat.id && store.draft.text == "PRIVATE" && !store.busy)
    guard case .issue = store.respond(to: .offer(tmp)) else { Issue.record("Offered temporary chat"); return }
    guard case .offered = store.respond(to: .offer(chat.id)) else { Issue.record("Offer failed"); return }
    #expect(store.phoneOffer == chat.id && store.draft.text == "PRIVATE")
    store.importing = true
    #expect(!store.acceptsCommands)
    store.requestTemporary()
    #expect(store.selection == chat.id)
    store.lock()
    #expect(store.phoneOffer == nil)
    guard case .issue = store.respond(to: .listWithPreviews), case .issue = store.respond(to: .list) else { Issue.record("Locked disclosure"); return }
}

@MainActor @Test func explicitPauseAndPermissionsPersistAcrossLaunches() throws {
    let domain = "phone-test." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: domain))
    defer { defaults.removePersistentDomain(forName: domain) }
    let host = PhoneHost(defaults: defaults)
    #expect(host.settings.shouldResume)
    host.pause() // sleep, lock, or termination
    #expect(PhoneHost(defaults: defaults).settings.shouldResume)
    host.pauseByUser()
    host.settings.access.effort = false
    host.settings.access.selected.insert("imprint")
    let next = PhoneHost(defaults: defaults)
    #expect(!next.settings.shouldResume && !next.settings.access.effort)
    #expect(next.settings.access.selected == ["focus", "imprint"])
    next.settings.paused = false
    next.settings.automatic = false
    #expect(!PhoneHost(defaults: defaults).settings.shouldResume)
    defaults.set(Data([1,2,3]), forKey: "phone.permissions.v1")
    #expect(PhoneHost(defaults: defaults).settings.access == .restricted)
}

@MainActor @Test func phonePolicyAppliesToUntrustedRequests() throws {
    let domain = "phone-test." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: domain))
    defer { defaults.removePersistentDomain(forName: domain) }
    let host = PhoneHost(defaults: defaults)
    let store = fixtureStore(phone: host)
    let id = try #require(store.selection)
    func refused(_ request: PhoneRequest) -> Bool {
        if case .issue = store.respond(to: request) { return true }
        return false
    }
    func send(_ options: PhoneOptions) -> PhoneRequest {
        .send(thread: nil, after: nil, id: UUID(), text: "fixture", options: options)
    }
    #expect(store.phoneControls.current?.id == "focus")
    #expect(refused(.selectModel("../model")))
    #expect(refused(.selectModel("imprint")))
    host.settings.access.effort = false
    host.settings.access.dictation = false
    host.settings.access.cards = false
    host.settings.access.handoff = false
    #expect(refused(.offer(id)))
    #expect(refused(send(.init(effort:"xhigh", cards:false))))
    #expect(refused(send(.init(effort:"auto", cards:true))))
    #expect(refused(send(.init(effort:"auto", cards:false, dictated:true))))
    #expect(refused(send(.init(effort:"auto", cards:false, model:"imprint"))))
    host.settings.access.selected = []
    #expect(store.phoneControls.current == nil)
    #expect(refused(send(.init(effort:"auto", cards:false))))
    host.settings.access.scope = .current
    host.settings.access.send = false
    #expect(refused(.send(thread:nil, after:nil, id:UUID(), text:"legacy")))
    #expect(!refused(.read(id)))
    #expect(!store.busy && !store.catalog.switching && store.phoneOffer == nil)
    store.lock()
    #expect(refused(.controls))
}

@MainActor @Test func lockBeforeReadClosesEvenAnAuthenticatedPeer() async throws {
    let store = fixtureStore()
    let key = PhoneGrant()
    var authorized = true
    store.phone.fixture(store, grant: key, session: { authorized })
    defer { store.phone.pause() }
    for _ in 0..<100 where !store.phone.available { try await Task.sleep(for: .milliseconds(25)) }
    let port = try #require(store.phone.fixturePort)
    let peer = PhoneLink(NWConnection(host: "127.0.0.1", port: port, using: key.parameters()))
    var granted = false, closed = false
    peer.closed = { closed = true }
    peer.start {
        granted = true
        authorized = false
        peer.send(PhoneRequest.list) {
            peer.read(PhoneResponse.self, limit: 4096) { _ in Issue.record("Data sent while locked") }
        }
    }
    for _ in 0..<120 where !closed { try await Task.sleep(for: .milliseconds(25)) }
    #expect(granted && closed && !store.phone.connected)
}

@MainActor @Test func invitationPresentationUsesHostDeadlineAndClearsOnPause() {
    let now = ContinuousClock.now
    #expect(PhoneConnection.remaining(until: now + PhoneHost.invitationLifetime, now: now) == "1:30")
    #expect(PhoneConnection.remaining(until: now + .milliseconds(2), now: now) == "0:01")
    #expect(PhoneConnection.remaining(until: now - .seconds(1), now: now) == "0:00")
    let host = fixtureStore().phone
    #expect(host.stage == .off)
    host.previewInvitation()
    #expect(host.stage == .scan)
    host.previewInvitation(code: "003021")
    #expect(host.stage == .verify)
    #expect(!host.consumeInvitation(now: now + .seconds(100)))
    #expect(host.consumeInvitation())
    #expect(host.stage == .finishing && host.verification == nil && host.deadline == nil)
    #expect(!host.consumeInvitation())
    host.pause()
    #expect(host.stage == .off && host.deadline == nil && host.verification == nil && host.invitation == nil)
}

@MainActor @Test func encryptedPhoneLoopback() async throws {
    let store = fixtureStore()
    let key = PhoneGrant()
    store.phone.fixture(store, grant: key, session: { true })
    defer { store.phone.pause() }
    for _ in 0..<100 where !store.phone.available { try await Task.sleep(for: .milliseconds(25)) }
    let port = try #require(store.phone.fixturePort)
    func peer(_ grant: PhoneGrant) -> PhoneLink {
        PhoneLink(NWConnection(host: "127.0.0.1", port: port, using: grant.parameters()))
    }
    #expect(store.phone.stage == .ready)
    let wrong = try #require(PhoneGrant(invitation: String(key.invitation.prefix(48)) + PhoneGrant().secret.base64EncodedString()))
    let rejected = peer(wrong)
    var refused = false
    rejected.closed = { refused = true }
    rejected.start { Issue.record("Wrong key admitted") }
    for _ in 0..<120 where !refused { try await Task.sleep(for: .milliseconds(25)) }
    #expect(refused && !store.phone.connected,
            "Peer \(rejected.connection.state) · host ready \(store.phone.available) · \(store.phone.issue ?? "no listener error")")
    try await Task.sleep(for: .milliseconds(100))
    let client = peer(key)
    let known = try #require(store.current?.turns.first?.id)
    var received = false, closed = false
    client.closed = { closed = true }
    client.start {
        #expect(client.confirmation?.count == 6)
        client.send(PhoneRequest.list) {
            client.read(PhoneResponse.self, limit: 4096) { response in
                #expect(store.phone.stage == .connected)
                guard case .index(let chats, _, _, let controls) = response, controls?.receipts == true,
                      chats.map(\.title) == ["Visible"], let chat = chats.first else {
                    Issue.record("Missing receipt capability"); return
                }
                client.send(PhoneRequest.receipt(known)) {
                    client.read(PhoneResponse.self, limit: 4096) { ack in
                        guard case .receipt(known, chat.id) = ack else { Issue.record("Wrong receipt"); return }
                        client.send(PhoneRequest.transfer(.init(kind: .draft, thread: chat.id, text: "incoming"))) {
                            client.read(PhoneResponse.self, limit: 4096) { offered in
                                if case .offered = offered { received = true }
                                client.read(PhoneResponse.self, limit: 4096) { _ in Issue.record("Unexpected frame") }
                            }
                        }
                    }
                }
            }
        }
    }
    for _ in 0..<120 where !received { try await Task.sleep(for: .milliseconds(25)) }
    #expect(received && store.phone.connected,
            "Peer \(client.connection.state) · established \(client.established) · Mac connected \(store.phone.connected)")
    #expect(store.incomingDraft?.text == "incoming" && store.draft.text == "PRIVATE")
    store.lock()
    for _ in 0..<80 where !closed { try await Task.sleep(for: .milliseconds(25)) }
    #expect(closed && !store.phone.available && !store.phone.connected)
}
#endif
