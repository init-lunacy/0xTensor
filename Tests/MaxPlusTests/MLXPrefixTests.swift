import CryptoKit
import Foundation
import Testing
@testable import MaxPlus

@Test func mlxScopeTicketsAreLaunchBoundAndOrdered() {
    var scope = MLXPrefix(key: SymmetricKey(data: Data(0..<32)))
    let thread = UUID()
    let first = scope.use(thread)
    #expect(first == "1.tS1UVLh9OkX+iEvjUKI23beucW0/RkYrXIQUsHQz2pw=")
    #expect(scope.use(thread) == first)
    #expect(scope.revoke() == "1.AtXgFsxJcKOipuqlyP9A5yNWGmu65t0EQxgHcqvGmAg=")
    #expect(scope.revoke() == nil)
    #expect(scope.use(thread).hasPrefix("2."))
    #expect(scope.use(UUID()).hasPrefix("3."))
    var fresh = MLXPrefix()
    #expect(fresh.use(thread) != first)
}

@Test func mlxScopeIsOnlyForNativeSavedLocalText() async throws {
    var plan = RequestPlan(turns: [], current: Turn(question: "Hello", mode: .local, effort: .auto))
    func allowed(_ plan: RequestPlan, temporary: Bool = false, remote: Bool = false, spoken: Bool = false) -> Bool {
        MLXPrefix.eligible(plan, temporary: temporary, remote: remote, spoken: spoken)
    }
    #expect(allowed(plan))
    #expect(!allowed(plan, temporary: true))
    #expect(!allowed(plan, remote: true))
    #expect(!allowed(plan, spoken: true))
    #expect(!allowed(RequestPlan(turns: [], current: Turn(question: "Lookup", mode: .web, effort: .low))))
    plan.observePolicy = true
    #expect(!allowed(plan))
    plan.observePolicy = false
    plan.studioSeed = 1
    #expect(!allowed(plan))
    plan.studioSeed = nil
    plan.prefixTicket = "never-serialize-this"
    let vault = Vault(folder: .temporaryDirectory, key: SymmetricKey(size: .bits256))
    let request = try await plan.encoded(using: vault)
    #expect(!String(decoding: request, as: UTF8.self).contains("never-serialize-this"))
}

@Test func mlxReuseTelemetryIsOptionalAndSeparateFromOutputTokens() throws {
    var turn = Turn(question: "Next", mode: .local, effort: .auto)
    let decoder = JSONDecoder()
    let old = try decoder.decode(StreamEvent.self, from: Data(#"{"usage":{"completion_tokens":7}}"#.utf8))
    try old.merge(into: &turn, elapsed: 1)
    #expect(turn.reusedPromptTokens == nil)
    let hit = try decoder.decode(StreamEvent.self, from: Data(#"{"usage":{"completion_tokens":11,"prompt_tokens_details":{"cached_tokens":768}}}"#.utf8))
    try hit.merge(into: &turn, elapsed: 2)
    #expect(turn.reusedPromptTokens == 768)
    #expect(turn.tokens == 11)
}

@Test func mlxInteractiveGuideStaysOutOfReplayedHistory() async throws {
    let vault = Vault(folder: .temporaryDirectory, key: SymmetricKey(size: .bits256))
    let previous = Turn(question: String(repeating: "Shared text. ", count: 200), mode: .local, effort: .auto,
                        answer: "Okay", state: .complete)
    let next = Turn(question: "Continue.", mode: .local, effort: .auto)
    func messages(_ turns: [Turn], _ current: Turn) async throws -> [String] {
        var plan = RequestPlan(turns: turns, current: current)
        plan.suppliedText = current.question + "\n\n" + WidgetGuide.hint
        let data = try await plan.encoded(using: vault)
        let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let messages = try #require(fields?["messages"] as? [[String: String]])
        return messages.compactMap { $0["content"] }
    }
    let first = try await messages([], previous)
    let second = try await messages([previous], next)
    #expect(first == [previous.question + "\n\n" + WidgetGuide.hint])
    #expect(second == [previous.question, previous.answer, next.question + "\n\n" + WidgetGuide.hint])
}
