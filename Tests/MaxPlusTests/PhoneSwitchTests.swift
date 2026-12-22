import Foundation
import Network
import Testing
@testable import MaxPlus

private enum PhoneAuthorityChange: CaseIterable, Sendable {
    case revoked, disconnected, replacedPeer
}

/// The candidate has completed verification. The second validation must reject changed authority
/// before the durable commit, then restore the predecessor without publishing the candidate.
@Test(arguments: PhoneAuthorityChange.allCases)
@MainActor private func phoneAuthorityChangeAfterVerificationRestoresSelection(
    _ change: PhoneAuthorityChange
) async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let domain = "phone-switch-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: domain))
    defer {
        try? FileManager.default.removeItem(at: folder)
        defaults.removePersistentDomain(forName: domain)
    }
    let selections = SelectionStore(url: folder.appending(path: "Selection.json"), defaults: defaults)
    let policy = PhonePermissions(defaults: defaults)
    policy.access.selected.insert(Weights.imprint.rawValue)
    let revision = policy.accessRevision
    let peer = PhoneLink(NWConnection(host: "127.0.0.1", port: 1, using: .tcp))
    let replacement = PhoneLink(NWConnection(host: "127.0.0.1", port: 1, using: .tcp))
    // Connections are never started. Only authenticated session identity is an input to this guard.
    var authorizedPeer: PhoneLink? = peer
    let previous = ModelSelection(profile: Profile(), effort: .auto)
    let target = ModelSelection(profile: Profile(weights: .imprint, runtime: .stock), effort: .low)
    var validations = 0
    var verified = false
    var restored = false
    var publications: [ModelSelection] = []
    var events: [String] = []

    await #expect(throws: AppFailure.self) {
        try await VerifiedSelectionSwitch(selections: selections, publish: { publications.append($0) }).apply(
            target: target, previous: previous, wasOnline: true, runID: nil,
            validate: {
                validations += 1
                events.append("validate")
                try policy.authorizeModelSwitch(
                    to: Weights.imprint.rawValue, active: Weights.focus.rawValue,
                    revision: revision, peer: peer, authorizedPeer: authorizedPeer)
            }, activate: { candidate in
                events.append("activate")
                let pending = try #require(selections.load().pending)
                #expect(pending.target == candidate)
                #expect(try selections.load().current == previous)
            }, check: {
                events.append("verify")
                verified = true
                switch change {
                case .revoked: policy.access.send = false
                case .disconnected: authorizedPeer = nil
                case .replacedPeer: authorizedPeer = replacement
                }
            }, restore: { selection, online in
                events.append("restore")
                #expect(verified)
                #expect(selection == previous)
                #expect(online)
                restored = true
            })
    }
    #expect(validations == 2)
    #expect(verified && restored)
    #expect(events == ["validate", "activate", "verify", "validate", "restore"])
    #expect(publications == [previous])
    let saved = try selections.load()
    #expect(saved.current == previous)
    #expect(saved.pending == nil)
    #expect(saved.verifiedRunID == nil)
    #expect(saved.previous == nil)
    // Reload from disk as a new launcher would; no target was durably committed.
    let reopened = SelectionStore(url: selections.url, defaults: defaults)
    #expect(try reopened.load().current == previous)
}
