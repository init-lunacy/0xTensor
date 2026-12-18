import CryptoKit
import Foundation
import Testing

@testable import MaxPlus

/// Explicit opt-in. These fixed public prompts exercise the backend's real network tools.
/// No history, uploads, Keychain items or user queries are read.
@Test(.enabled(if: ProcessInfo.processInfo.environment["MAXPLUS_PUBLIC_TOOLS"] == "1"))
func publicToolRoundTrips() async throws {
    let root = URL(filePath: try #require(ProcessInfo.processInfo.environment["MAXPLUS_SERVICE"]))
    try Listener.verify(at: root)
    try await Listener.confirm()
    let vault = Vault(folder: .temporaryDirectory, key: SymmetricKey(size: .bits256))
    let cases: [(ChatMode, String)] = [
        (.browser, "Open https://example.org/ and quote just the main heading."),
        (.web, "Which organization maintains the example.org example domain? Cite a source briefly."),
        (.deep, "What is the purpose of the example.org domain? Cite two sources in one sentence."),
    ]
    for (mode, question) in cases {
        do {
            let plan = RequestPlan(
                turns: [], current: Turn(question: question, mode: mode, effort: .auto))
            let reply = try await ChatClient.generate(plan, vault: vault, root: root) { _ in }
            #expect(reply.state == .complete)
            #expect(!reply.actions.isEmpty)
            #expect(reply.sources.contains { $0.link != nil })
            if mode == .browser { #expect(reply.answer.lowercased().contains("example domain")) }
            print("\(mode.label) • \(reply.actions.count) events • \(reply.sources.count) sources")
        } catch {
            Issue.record("\(mode.label) failed • \(error.localizedDescription)")
        }
    }
}
