import Foundation
import Testing

@testable import MaxPlus

private func chartTurn(_ value: Double, extra: String = "", state: Turn.State = .complete) -> Turn {
    var turn = Turn(question: "fixture", mode: .local, effort: .auto)
    turn.state = state
    turn.answer = """
        ```max-ui
        {"version":1,"items":[{"id":"table","type":"chart","points":[{"label":"Aster","value":12},{"label":"Birch","value":\(value)},{"label":"Cedar","value":9}]}]}
        ```
        """ + extra
    return turn
}

@Test func assistantArtifactRequiresCorrectFreshChart() throws {
    #expect(AssistantCheck.grade(chartTurn(27), corrected: false) == .passed)
    #expect(AssistantCheck.grade(chartTurn(18), corrected: true) == .passed)
    #expect(AssistantCheck.grade(chartTurn(27), corrected: true) == .incorrectValues)
    #expect(AssistantCheck.grade(chartTurn(18, state: .stopped), corrected: true) == .incomplete)
    #expect(AssistantCheck.grade(chartTurn(18, extra: chartTurn(27).answer), corrected: true) == .invalidArtifact)
    var fluent = chartTurn(18)
    fluent.answer = "The corrected value for Birch is eighteen."
    #expect(AssistantCheck.grade(fluent, corrected: true) == .invalidArtifact)
    fluent.answer = "```max-ui\n{\"version\":2,\"items\":[]}\n```"
    #expect(AssistantCheck.grade(fluent, corrected: true) == .invalidArtifact)
    #expect(StudioFiles.isDigest(try AssistantCheck.fingerprint))
}

@Test func assistantFixtureUsesProductionSerializationAndIsolatedTwoTurns() async throws {
    let result = try await AssistantCheck.evaluate(
        profile: Profile(), runtime: .tuned, root: .temporaryDirectory
    ) { plan, vault, _ in
        let bytes = try await plan.encoded(using: vault)
        let request = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let messages = try #require(request["messages"] as? [[String: Any]])
        #expect(request["mode"] as? String == "local")
        #expect(request["studio_seed"] == nil && request["studio_route"] == nil)
        #expect(request["memory"] != nil)
        #expect(plan.notes.isEmpty && plan.recall.isEmpty && plan.temporary.isEmpty)
        #expect(plan.current.attachments.isEmpty)
        let folder = await vault.folder
        #expect(folder.lastPathComponent.hasPrefix("AssistantCheck-"))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "table.csv").path))
        let last = try #require(messages.last?["content"] as? String)
        #expect(last.contains(WidgetGuide.hint))
        if plan.turns.isEmpty {
            #expect(messages.count == 1)
            #expect(last.contains(AssistantCheck.table))
        } else {
            #expect(messages.count == 3)
            #expect(messages[1]["role"] as? String == "assistant")
            #expect(last.contains(AssistantCheck.correction))
        }
        var reply = chartTurn(plan.turns.isEmpty ? 27 : 18)
        reply.id = plan.current.id
        reply.question = plan.current.question
        return reply
    }
    #expect(result.passed && result.seconds.count == 2)
    let exported = String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
    for hidden in ["Aster", "Birch", "Cedar", "question", "answer", "/Users/", "table.csv"] {
        #expect(!exported.contains(hidden))
    }
}

@Test func assistantFixtureReportsStaleCorrectionSeparately() async throws {
    let result = try await AssistantCheck.evaluate(
        profile: Profile(), runtime: .tuned, root: .temporaryDirectory
    ) { plan, _, _ in
        var reply = chartTurn(27)
        reply.id = plan.current.id
        reply.question = plan.current.question
        return reply
    }
    #expect(!result.passed && result.first == .passed && result.correction == .incorrectValues)
}
