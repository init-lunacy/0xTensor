import CryptoKit
import Foundation
import Testing

@testable import MaxPlus

@Test func plansAreBoundedAndCanonical() throws {
    let plan = Experiment()
    let data = try JSONEncoder().encode(plan)
    #expect(try Experiment.importPlan(data) == plan)
    var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    object["command"] = "/bin/false"
    #expect(throws: AppFailure.self) {
        try Experiment.importPlan(JSONSerialization.data(withJSONObject: object))
    }
    var alternate = plan
    alternate.efforts.reverse()
    #expect(alternate.trials == plan.trials)
    alternate.weights = [.focus, .imprint]
    alternate.runtimes = [.tuned, .stock]
    alternate.formats = [false, true]
    #expect(alternate.trials.count == 16)
    alternate.corpus = .combined
    #expect(throws: AppFailure.self) { try alternate.validate() }
    alternate = plan
    alternate.weights = [.imprint, .imprint]
    #expect(throws: AppFailure.self) { try alternate.validate() }
    alternate = plan
    alternate.repetitions = Int.max
    #expect(throws: AppFailure.self) { try alternate.validate() }
}

@Test func rankingRequiresCompleteEligibleMeasurements() throws {
    var plan = Experiment()
    func row(_ n: Int, _ seconds: Double, _ hits: Int, _ gib: Double) -> TrialResult {
        let values = (0..<4).map {
            TrialSample(
                prompt: "probe\($0)", pass: 0, correct: $0 < hits, seconds: seconds,
                firstText: seconds / 2, peakGiB: gib, decodeRate: nil, thermal: "nominal")
        }
        return TrialResult(trial: plan.trials[n], samples: values)
    }
    var run = try Measurement(plan: plan, probes: [])
    run.results = [row(0, 3, 4, 20), row(1, 0.5, 3, 19)]
    #expect(run.winner == nil)
    run.finished = true
    #expect(run.winner?.trial.effort == .auto)
    run.results[0] = row(0, 1, 4, 23)
    #expect(run.winner == nil)
    run.results = [row(0, 1, 4, 20), row(1, 1, 4, 20)]
    let first = run.winner?.id
    run.results.reverse()
    #expect(run.winner?.id == first)
    plan.minimumAccuracy = 75
    plan.quality = 0
    plan.latency = 100
    var faster = try Measurement(plan: plan, probes: [])
    faster.results = [row(0, 3, 4, 20), row(1, 0.5, 3, 19)]
    faster.finished = true
    #expect(faster.winner?.trial.effort == .low)
    faster.results.removeLast()
    #expect(faster.winner == nil)
}

@Test func originalPatternsAndToolsAreRequired() {
    let question = Probe(id: "app-filter", q: "Question", pattern: "^84$", answer: nil, tool: "Python")
    var reply = Turn(question: "Q", mode: .local, effort: .auto, answer: "**84**", state: .complete)
    #expect(!question.accepts(reply))
    reply.actions = ["Python · 84"]
    #expect(question.accepts(reply))
    reply.answer = "184"
    #expect(!question.accepts(reply))
    reply.answer = "84"
    reply.actions.append("Output limit reached · ask to continue")
    #expect(!question.accepts(reply))
}

@Test func alternateEvidenceUsesOnlyLocalGeneration() async throws {
    let turn = Turn(question: "A test", mode: .web, effort: .auto)
    let plan = RequestPlan(turns: [], current: turn, notes: ["sensitive test"]).withEvidence(
        .wikipedia,
        [Source(url: "https://en.wikipedia.org/wiki/Apple", title: "Apple", quote: "A fruit")])
    let data = try await plan.encoded(
        using: Vault(folder: .temporaryDirectory, key: SymmetricKey(size: .bits256)))
    let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(body["mode"] as? String == "local")
    #expect(body["memory"] == nil)
    #expect(String(decoding: data, as: UTF8.self).contains("A fruit"))
    #expect(!String(decoding: data, as: UTF8.self).contains("sensitive test"))
    #expect(plan.current.question == "A test")
}
