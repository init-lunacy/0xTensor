import Foundation
import Testing
@testable import MaxPlus

func tuneFixture(mlx: Bool = false, preferences: TunePreferences = .init()) throws -> Campaign {
    let hash = String(repeating: "b", count: 64)
    let source = StudioSource.imported(ModelAsset(id: hash, family: mlx ? "MLX-LM" : "fixture",
        gguf: !mlx, splash: false, nvfp4: false, recurrent: false))
    let backend: StudioBackend = mlx ? .mlxLM : .llama
    var profile = Profile(weights: source.weights, routing: .apex)
    profile.deployment = Deployment(source: source, backend: backend)
    let intent = try TuneIntent(baseline: Trial(profile: profile, effort: .auto), preferences: preferences)
    let device = DeviceStamp(chip: "Test", system: "fixture", engineHash: hash, modelHash: hash,
        cores: 10, gpuCores: 10, bytes: 24 << 30, lowPower: false, power: "AC", available: [backend])
    let ids = (0..<106).map { ($0 < 14 ? "app-" : "case-") + String($0) }
    let plan = CampaignPlan(version: 5, options: intent.options, goals: intent.goals,
        device: device, bankHash: hash, suiteHash: hash, finalIDs: ids, toolIDs: ["case-15"], intent: intent)
    try plan.validate()
    return Campaign(plan: plan, prior: [])
}

@Test func tuneFreezesPolicyAndSchedule() throws {
    for mlx in [false,true] {
        var settings = TunePreferences()
        settings.explore = true
        let run = try tuneFixture(mlx: mlx, preferences: settings)
        #expect(run.plan.intent?.replyLimit == (mlx ? 668 : 676))
        #expect(try run.next()?.index == 0)
        let copy = try JSONDecoder().decode(Campaign.self, from: JSONEncoder().encode(run))
        try copy.validate(allowPartial: true)
        var changed = copy.plan
        changed.options.useHistory = true
        #expect(throws: (any Error).self) { try changed.validate() }
        changed.intent = nil
        #expect(throws: (any Error).self) { try changed.validate() }
    }
    var settings = TunePreferences()
    settings.completion = 0
    #expect(throws: (any Error).self) { try tuneFixture(preferences: settings) }
}

private func altered(_ row: StudioRow, _ edit: (inout TrialResult) -> Void) -> StudioRow {
    var result = row.result
    edit(&result)
    return StudioRow(job: row.job, result: result, setupSeconds: row.setupSeconds, thermal: row.thermal,
                     power: row.power, lowPower: row.lowPower, execution: row.execution, provider: row.provider)
}

private func experiment(_ settings: TunePreferences = .init(), mlx: Bool = false,
                        misses: Set<String> = [], seconds: Double = 0.7, peak: Double = 12) throws -> Campaign {
    var run = try tuneFixture(mlx: mlx, preferences: settings)
    while let job = try run.next() {
        run.rows.append(try storageRow(run, job: job, misses: misses, seconds: seconds, peak: peak))
    }
    run.finished = true
    return run
}

@Test func tuneProtectsIdentitiesOnBothPassesAndControls() throws {
    var p = TunePreferences()
    p.explore = false
    for mlx in [false,true] {
        let run = try experiment(p, mlx: mlx)
        #expect(run.rows.map(\.job.index) == [0,1,0,0,1,0])
        #expect(run.rows.reduce(0) { $0 + $1.result.samples.count } == 660)
        let report = try run.report()
        #expect(report.winner == run.plan.intent?.candidates.first)
        #expect(report.tuning?.effects.count == 2)
        var bad = run
        bad.rows.remove(at: 1)
        #expect(throws: (any Error).self) { try bad.report() }
        bad = run
        bad.rows[4].provider = run.rows[0].provider
        #expect(throws: (any Error).self) { try bad.report() }
        bad = run
        bad.rows[4] = altered(bad.rows[4]) { $0.samples.swapAt(0,1) }
        #expect(throws: (any Error).self) { try bad.report() }
    }
    p.lossPoints = 2
    for id in ["app-3", "case-15"] {
        let decision = try #require(try experiment(p, misses: [id]).report().tuning)
        #expect(decision.outcome == .keep)
        #expect(decision.effects.allSatisfy { $0.lost.count == 2 && $0.violation != nil })
    }
    let allowed = try #require(try experiment(p, misses: ["case-44","case-52"]).report().tuning)
    #expect(allowed.effects.allSatisfy { $0.violation == nil && $0.lost.count == 4 })
    #expect(allowed.outcome == .uncertain)
    let refused = try experiment(p, misses: ["case-44","case-52","case-55"]).report()
    #expect(refused.tuning?.outcome == .keep)
}

@Test func tuneKeepsDiagnosticsAndLimitsOutsideTheScore() throws {
    var p = TunePreferences()
    p.completion = 0
    p.memory = 100
    let memory = try experiment(p, seconds: 1, peak: 8).report()
    #expect(memory.winner == nil)
    #expect(memory.tuning?.effects.count == 4)
    #expect(memory.tuning?.reason.contains("reverse-order") == true)
    p.memory = 0
    p.firstText = 100
    let strict = try experiment(p, seconds: 1.01)
    #expect(strict.at(.final).isEmpty)
    p.slowdown = 2
    let practical = try experiment(p, seconds: 1.01)
    #expect(practical.at(.final).count == 1)
    #expect(try practical.report().winner == nil)
    var missing = practical
    let i = missing.rows.count - 2
    missing.rows[i] = altered(missing.rows[i]) { $0.samples[0].visibleSeconds = nil }
    #expect(try missing.report().tuning?.stop == .incomplete)
    p.minutes = 1
    let tooShort = try experiment(p)
    #expect(tooShort.at(.opening).isEmpty)
    #expect(try tooShort.report().tuning?.stop == .budget)
}

@Test func tuneRoutingExploresInteractionsAndResearchNeedsLiveConsent() throws {
    let original = try experiment(seconds: 1)
    let report = try original.report()
    let shared = try ResearchSnapshot(run: original, report: report)
    let data = String(decoding: try JSONEncoder().encode(shared), as: UTF8.self)
    #expect(!data.contains(original.plan.device.modelHash))
    #expect(!data.contains("case-15") && !data.contains("app-1"))
    let parent = try #require(shared.routingQuestions?["greedy"])
    let idea = ResearchProposal(kind: .idea, title: "Routing test", hypothesis: "Try greedy.", parent: parent)
    let intent = try TuneResearch.review(idea, original: original, shared: shared)
    #expect(intent.candidates.count == 7)
    #expect(intent.preferences.alternateRoute == .greedy)
    #expect(intent.preferences.lossPoints == 0)
    let result = try experiment(intent.preferences)
    #expect(Set(result.at(.pilot).map(\.job.index)).count == 8)
    #expect(try result.report().coverage == 8)
    #expect(throws: (any Error).self) { try TuneResearch.review(idea, original: original, shared: nil) }
    let folder = URL(filePath: FileManager.default.currentDirectoryPath).appending(path: ".build/\(UUID())")
    defer { try? FileManager.default.removeItem(at: folder) }
    let shelf = ResearchShelf(folder: folder)
    try shelf.publish(shared)
    _ = try shelf.submit(idea)
    let source = try #require(intent.research)
    var plan = result.plan
    plan.intent = intent
    try source.verify(plan: plan, original: original, shelf: shelf)
    try shelf.publish(nil)
    #expect(throws: (any Error).self) { try source.verify(plan: plan, original: original, shelf: shelf) }
    try shelf.publish(shared)
    try shelf.dismiss(idea.id)
    #expect(throws: (any Error).self) { try source.verify(plan: plan, original: original, shelf: shelf) }
}

@Test func tuneReservesConfirmationAndNeverCountsAnUnmeasuredSetting() throws {
    var short = TunePreferences()
    short.minutes = 11
    let run = try experiment(short)
    let report = try run.report()
    #expect(run.at(.pilot).count == 3)
    #expect(report.coverage == 2)
    #expect(report.total == 4)
    #expect(report.winner == nil)
    #expect(report.tuning?.stop == .budget)
    let full = try experiment()
    #expect(try full.report().coverage == 4)
}

@Test func tuneRankChangesWithTheRequestedTradeoff() throws {
    let run = try experiment(misses: ["case-20","case-45"], seconds: 0.8)
    let final = try #require(run.at(.final).first?.result)
    let reference = try #require(run.at(.opening).first?.result)
    var policy = TunePreferences()
    policy.completion = 80
    policy.quality = 20
    let fast = try #require(policy.score(final, against: reference))
    policy.completion = 20
    policy.quality = 80
    let accurate = try #require(policy.score(final, against: reference))
    #expect(abs(fast - 1.2226415) < 0.00001)
    #expect(abs(accurate + 1.10943396) < 0.00001)
    #expect(try run.report().winner == nil)
}
