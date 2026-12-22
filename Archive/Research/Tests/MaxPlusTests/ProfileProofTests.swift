import Foundation
import Testing
@testable import MaxPlus

private func comparison(mlx: Bool = false, goal: ProfileProof.Goal = .completion,
                        explore: Bool = false) throws -> Campaign {
    let hash = String(repeating: "b", count: 64)
    let source = StudioSource.imported(ModelAsset(id: hash, family: mlx ? "MLX-LM" : "fixture",
        gguf: !mlx, splash: false, nvfp4: false, recurrent: false))
    let backend: StudioBackend = mlx ? .mlxLM : .llama
    var profile = Profile(weights: source.weights, routing: .apex)
    profile.deployment = Deployment(source: source, backend: backend)
    let proof = try ProfileProof(baseline: Trial(profile: profile, effort: .auto), goal: goal, explore: explore)
    let device = DeviceStamp(chip: "Test", system: "fixture", engineHash: hash, modelHash: hash,
        cores: 10, gpuCores: 10, bytes: 24 << 30, lowPower: false, power: "AC", available: [backend])
    let ids = (0..<106).map { ($0 < 14 ? "app-" : "case-") + String($0) }
    let plan = CampaignPlan(version: 4, options: proof.options,
        goals: Experiment(corpus: .combined, repetitions: 2, minimumAccuracy: 95),
        device: device, bankHash: hash, suiteHash: hash, finalIDs: ids, toolIDs: ["case-15"], proof: proof)
    try plan.validate()
    return Campaign(plan: plan, prior: [])
}

private func measured(_ template: Campaign, gain: Double = 0.1, lost: String? = nil,
                      drift: Double = 0, firstGain: Double? = nil) throws -> Campaign {
    var run = template
    let proof = try #require(run.plan.proof)
    while let job = try run.next() {
        let config = try #require(job.trial.profile.deployment)
        let changed = job.trial != proof.baseline
        let seconds = changed ? 1 - gain : (job.stage == .closing ? 1 + drift : 1)
        let first = changed ? 0.4 * (1 - (firstGain ?? gain)) : 0.4
        var result = TrialResult(trial: job.trial)
        for i in 0..<job.stage.replyCount {
            let pass = i / job.stage.range.count
            let id = job.stage.full ? run.plan.finalIDs[ProbeOrder.index(i, pass: pass, count: 106)] : AdaptiveScreen.ids[i]
            let miss = changed ? id == lost : lost != nil && id == "app-2"
            result.samples.append(TrialSample(prompt: id, pass: pass, correct: !miss, seconds: seconds,
                firstText: first, peakGiB: 12, decodeRate: 20, thermal: "nominal",
                trace: RequestTrace(policy: "apex", concise: false, effort: "auto"), visibleSeconds: first))
        }
        let settings = config.backend == .llama
            ? ProviderSettings(provider: "llama.cpp", verification: "native-startup",
                prefix_cache_policy: "disabled-for-proof", threads: config.threads)
            : ProviderSettings(provider: "mlx-lm", verification: "provider-applied",
                prefix_cache_policy: "none", prefill_step_size: config.prefill ?? 256)
        run.rows.append(StudioRow(job: job, result: result, setupSeconds: 1, thermal: "nominal",
            power: "AC", lowPower: false, execution: ExecutionCost(build: 0, activation: 0.3, warmup: 0.7,
            reused: false), provider: settings))
    }
    run.finished = true
    return run
}

@Test func proofReplaysBothProvidersFromDurableEvidence() async throws {
    let folder = URL(filePath: FileManager.default.currentDirectoryPath)
        .appending(path: ".build").appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let database = KnowledgeStore(folder: folder)
    for mlx in [false,true] {
        let run = try measured(comparison(mlx: mlx))
        #expect(run.rows.map(\.job.stage) == [.pilot,.pilot,.pilot,.opening,.final,.closing])
        #expect(run.rows.reduce(0) { $0 + $1.result.samples.count } == 660)
        #expect(run.plan.proof?.replyLimit == 660)
        #expect(run.at(.final).first?.job.index == 0)
        try await database.save(run)
        let restored = try await database.finished(run.id)
        let report = try restored.report()
        #expect(report.winner != nil && report.winner == run.plan.proof?.candidates.first)
        #expect(report.proofResult?.effects.count == 2)
        #expect(try await database.history(run.plan).isEmpty)
        #expect(throws: (any Error).self) { try run.plan.proof?.baseline.profile.deployment?.validate(Profile()) }
    }
}

@Test func proofDoesNotOpenHoldoutOnFlatOrSlowerScreen() throws {
    for gain in [0.0, -0.1, 0.02] {
        let run = try measured(comparison(explore: true), gain: gain)
        #expect(run.rows.count == 5)
        #expect(run.rows.allSatisfy { $0.job.stage == .pilot })
        #expect(try run.report().winner == nil)
        #expect(try run.report().proofResult?.outcome == .keep)
    }
}

@Test func proofChecksAnswerIdentityDriftAndAppliedSettings() throws {
    let base = try comparison()
    for id in ["app-1", "case-15", "case-96"] {
        let run = try measured(base, lost: id)
        #expect(try run.report().proofResult?.outcome == .keep)
    }
    let drift = try measured(base, drift: 0.16)
    #expect(try drift.report().proofResult?.outcome == .uncertain)
    var wrong = try measured(base)
    wrong.rows[4].provider?.threads = 4
    #expect(throws: (any Error).self) { try wrong.validate() }
    var missing = try measured(base)
    missing.rows.removeLast()
    #expect(throws: (any Error).self) { try missing.validate() }
}

@Test func proofDoesNotTradeOneFailureTypeForAnother() throws {
    var run = try measured(comparison())
    for index in run.rows.indices where run.rows[index].job.stage.full {
        let row = run.rows[index]
        let candidate = row.job.stage == .final
        var result = row.result
        let first = result.samples[0]
        result.samples[0] = TrialSample(
            prompt: first.prompt, pass: first.pass, correct: false, seconds: first.seconds,
            firstText: first.firstText, peakGiB: first.peakGiB, decodeRate: first.decodeRate,
            thermal: first.thermal, emptyAnswer: candidate, outputLimit: !candidate, trace: first.trace)
        run.rows[index] = StudioRow(job: row.job, result: result, setupSeconds: row.setupSeconds,
            thermal: row.thermal, power: row.power, lowPower: row.lowPower, execution: row.execution, provider: row.provider)
    }
    let decision = try run.report()
    #expect(decision.proofResult?.outcome == .keep)
    #expect(decision.winner == nil)
}

@Test func proofUsesTheRequestedMetricWithoutSacrificingCompletion() throws {
    let base = try comparison(goal: .firstText)
    let fasterStart = try measured(base, gain: 0, firstGain: 0.5)
    #expect(try fasterStart.report().winner != nil)
    let slower = try measured(base, gain: -0.1, firstGain: 0.5)
    #expect(try slower.report().winner == nil)
    var missing = fasterStart
    let row = missing.rows[4]
    var result = row.result
    result.samples[0].visibleSeconds = nil
    missing.rows[4] = StudioRow(job: row.job, result: result, setupSeconds: row.setupSeconds,
        thermal: row.thermal, power: row.power, lowPower: row.lowPower, execution: row.execution, provider: row.provider)
    #expect(try missing.report().proofResult?.outcome == .uncertain)
    let fixed = try measured(comparison(), gain: 0, firstGain: 0.5)
    #expect(try fixed.report().winner == nil)
}

@Test func proofKeepsLegacyKeysAndRejectsUnsupportedControls() throws {
    let run = try comparison(mlx: true, explore: true)
    let proof = try #require(run.plan.proof)
    #expect(proof.candidates.count == 2)
    #expect(proof.candidates[0].profile.resident != proof.baseline.profile.resident)
    #expect(!proof.baseline.profile.key.contains("prefill"))
    let args = try proof.candidates[0].profile.guardianArguments(at: .temporaryDirectory)
    #expect(Array(args.suffix(2)) == ["prefill-v1", "512"])
    var bad = proof.candidates[0].profile
    bad.deployment?.prefill = 1024
    #expect(throws: (any Error).self) { try bad.guardianArguments(at: .temporaryDirectory) }
    #expect(throws: (any Error).self) {
        try ProfileProof(baseline: Trial(profile: Profile(), effort: .auto), goal: .completion)
    }
}



@Test func proofDoesNotMutateHistoricalCoordinates() throws {
    let run = try measured(comparison(explore: true))
    let partial = Campaign(plan: run.plan, prior: [], rows: Array(run.rows.prefix(6)))
    try partial.validate(allowPartial: true)
    #expect(partial.reusableScreens.count == 5)
    let resumed = Campaign(plan: run.plan, prior: [], rows: partial.reusableScreens, resumed: true)
    #expect(try resumed.next()?.stage == .opening)
    var bad = run.plan
    bad.options.seed += 1
    #expect(try bad.context() == run.plan.context())
    #expect(try StudioFiles.fingerprint(bad) != StudioFiles.fingerprint(run.plan))
    #expect(throws: (any Error).self) { try bad.validate() }
    let snapshot = try ResearchSnapshot(run: run, report: run.report())
    #expect(snapshot.pilots.map { $0.settings["CPU threads"] } == ["4", "6", "2", "8", "4"])
}
