import Foundation
import Testing

@testable import MaxPlus

private func options3() -> StudioOptions {
    var o = StudioOptions.adaptive
    o.backends = [.tuned, .stock]
    o.axes = [.routing, .cache]
    o.finalists = 1
    o.budget = 4
    return o
}
private func experiment(_ o: StudioOptions) -> CampaignPlan {
    var g = Experiment()
    g.corpus = .combined
    g.repetitions = 2
    g.minimumAccuracy = 0
    let h = String(repeating: "3", count: 64)
    let device = DeviceStamp(
        chip: "M4", system: "test", engineHash: h, modelHash: h, cores: 10, gpuCores: 10,
        bytes: 32 << 30, lowPower: false, power: "AC", available: o.backends)
    return CampaignPlan(
        version: 3, options: o, goals: g, device: device,
        bankHash: o.observes ? (try! StudioFiles.fingerprint(o.bankDesign.pool)) : h,
        suiteHash: h,
        finalIDs: (0..<106).map { ($0 < 14 ? "app-" : "outside-") + String($0) }, toolIDs: ["outside-80"]
    )
}
private enum Fixture { case faster, toolLoss, flat, retry, memory }
private func generated(
    _ opts: StudioOptions, _ scenario: Fixture = .faster, prior: [PilotObservation] = []
) throws -> Campaign {
    var run = Campaign(plan: experiment(opts), prior: prior)
    while let job = try run.next() {
        let t = job.trial
        let full = job.stage.full
        let winner = job.stage == .final
        let a = job.index == 0
        let tool = scenario == .retry && a
        let duration =
            full ? (winner && scenario != .flat ? 0.7 : 1.0) : (scenario == .flat ? 1 : (a ? 1.4 : 0.8))
        var samples = [TrialSample]()
        for p in 0..<(full ? 2 : 1) {
            for j in job.stage.range {
                let id =
                    full
                    ? run.plan.finalIDs[(j + 3 * p) % 106]
                    : job.screen?[j - job.stage.range.lowerBound] ?? AdaptiveScreen.ids[j]
                let loss =
                    scenario == .toolLoss && full && (winner ? id == "outside-80" : id == "outside-79")
                var trace = RequestTrace(
                    policy: t.profile.routing.rawValue, concise: t.profile.deployment?.concise == true,
                    effort: t.effort == .auto ? "high" : t.effort.rawValue)
                trace.allowance = t.profile.deployment?.allowance
                trace.calls = tool ? 2 : 0
                samples.append(
                    TrialSample(
                        prompt: id, pass: p, correct: !loss, seconds: duration, firstText: 0.3,
                        peakGiB: scenario == .memory && a ? 21.8 : 17, decodeRate: 67,
                        thermal: "nominal", toolRetries: tool ? 2 : 0,
                        trace: t.profile.deployment != nil ? trace : nil))
            }
        }
        run.rows.append(
            StudioRow(
                job: job, result: TrialResult(trial: t, samples: samples), setupSeconds: 1,
                thermal: "nominal", power: "AC", lowPower: false,
                execution: ExecutionCost(build: 0, activation: 0.8, warmup: 0.1, reused: false)))
    }
    run.finished = true
    return run
}

@Test func effectiveSpaceRemovesInactivePolicies() throws {
    var o = StudioOptions.adaptive
    o.axes.removeAll { $0 == .thinking }
    let domain = try Domain(o)
    #expect(domain.space.count == 179200)
    #expect(domain.count == 107520)
    o.axes = [.routing, .effort, .thinking, .cache]
    let limited = try Domain(o)
    #expect(limited.count == 64)
    #expect((0..<limited.space.count).filter(limited.admits).count == limited.count)
    #expect(!limited.admits(5))
    #expect(limited.admits(1))
    o.tuning?.permitEdits = false
    o.axes += [.weights, .selector]
    let noBuild = try Domain(o)
    #expect(noBuild.count == limited.count)
    #expect(noBuild.admits(0))
    #expect(!noBuild.admits(noBuild.space.count - 1))
}

@Test func measurementsControlPivotAndHotReuse() throws {
    var o = options3()
    o.protectedRun = false
    let tool = try generated(o, .retry)
    let first = tool.rows[1].job
    #expect(first.trial.profile.routing == .repair)
    #expect(first.proposal?.proposal?.costClass == .request)
    #expect(first.proposal?.proposal?.pivot == .tool)
    let pressure = try generated(o, .memory)
    #expect(pressure.rows[1].job.trial.profile.compactKV)
    #expect(pressure.rows[1].job.proposal?.proposal?.costClass == .restart)
    let data = try JSONEncoder().encode(tool)
    let copy = try JSONDecoder().decode(Campaign.self, from: data)
    try copy.validate()
    #expect(try copy.report().winner == nil)
    #expect(try copy.report().study?.diagnostics.first?.assessment.failedCalls == 16)
    var broken = copy
    let i = broken.rows[1]
    broken.rows[1] = StudioRow(
        job: i.job, result: tool.rows[0].result, setupSeconds: 1, thermal: "nominal", power: "AC",
        lowPower: false, execution: i.execution)
    #expect(throws: AppFailure.self) { try broken.validate() }
}

@Test func protectBothPassesAndToolsAgainstAllControls() throws {
    let o = options3()
    let run = try generated(o)
    let report = try run.report()
    #expect(report.winner != nil && report.checks.first?.comparisons.count == 3)
    #expect(run.at(.opening).first?.result.samples.count == 212)
    let loss = try generated(o, .toolLoss).report()
    #expect(loss.winner == nil && loss.checks.first?.comparisons.first?.subsetPassed == false)
    var bad = run
    bad.rows.removeLast()
    #expect(throws: AppFailure.self) { try bad.validate() }
    bad.finished = false
    try bad.validate(allowPartial: true)
    #expect(try bad.next()?.stage == .closing)
}

@Test func strategiesReplayAndTimeBudgetPreservesFinalValidation() throws {
    for method in StudioMethod.allCases {
        var o = options3()
        o.method = method
        o.budget = 8
        let study = try generated(o)
        try study.validate()
        #expect(Set(study.measured.map(\.index)).count == 8)
        let expected = study.survivors(through: .pilot, limit: 4)
        #expect(study.at(.cut).map(\.job.index) == expected)
    }
    var o = options3()
    o.budget = 15
    o.tuning?.minutes = 1
    let study = try generated(o)
    #expect(try study.report().study?.stop == .time)
    #expect(study.at(.pilot).count < 15 && study.at(.closing).count == 1)
    #expect(try !study.report().agentReview)
}

@Test func transferIsBySemanticIdentityAndCountsRepeats() async throws {
    var o = options3()
    o.protectedRun = false
    let a = try generated(o, .retry)
    let b = try generated(o, .retry)
    let folder = URL(filePath: FileManager.default.currentDirectoryPath).appending(
        path: ".build/" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let db = KnowledgeStore(folder: folder)
    try await db.save(a)
    try await db.save(b)
    o.axes = [.routing, .effort, .cache]
    let history = try await db.history(experiment(o))
    #expect(history.count == 4 && history.allSatisfy { $0.repeats == 2 })
    #expect(history.contains { $0.index == 40 })
    #expect(!history.contains { $0.index == 8 })
    let next = try generated(o, .flat, prior: history)
    try next.validate()
    #expect(next.rows[1].job.proposal?.proposal?.strategy == .retest)
    o.source = .installed(.imprint)
    #expect(try await db.history(experiment(o)).isEmpty)
}

@Test func convergenceNeedsIndependentProtectedEvidence() throws {
    var o = StudioOptions.adaptive
    o.source = .imported(
        ModelAsset(
            id: String(repeating: "a", count: 64), family: "GGUF", gguf: true, splash: false,
            nvfp4: false, recurrent: false))
    o.backends = [.llama]
    o.axes = o.supported
    o.budget = 24
    o.tuning?.depth = .quick
    let a = try generated(o, .flat)
    o.seed = 1337
    let b = try generated(o, .flat)
    #expect(try Orchestrator(a).untested.isEmpty)
    #expect(try Orchestrator(b).untested.isEmpty)
    #expect(try a.report().study?.stop == .plateau)
    #expect(try !b.report().agentReview)
    #expect(try b.report(previous: a).agentReview)
    var resumed = b
    resumed.resumed = true
    #expect(try !resumed.report(previous: a).agentReview)
    o.axes = [.routing]
    o.budget = 4
    #expect(try !generated(o, .flat).report(previous: a).agentReview)
}

@Test func actualInventoryInspectsLocalModel() throws {
    guard let path = ProcessInfo.processInfo.environment["MAXPLUS_DISCOVERY_ROOT"] else { return }
    let model = try ModelInventory.read(.installed(.focus), root: URL(filePath: path), workingSet: 0)
    #expect(
        model.weightBytes > 1 << 30 && model.shards > 1 && model.bits.count >= 2 && model.visionDeclared)
}

@Test func actualM4EvidenceHasConsistentTracesAndTransitions() throws {
    let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    let live = try JSONDecoder().decode(
        Campaign.self, from: Data(contentsOf: folder.appending(path: "Docs/Auto/Studio3/FocusRun.json")))
    let report = try live.report()
    #expect(live.at(.cut).map(\.job.index) == [2, 1])
    #expect(live.at(.check).first?.job.index == 2)
    #expect(report.study?.reused == 4 && report.winner == nil)
    #expect(report.study?.measuredReplies == 50 && report.study?.validatedAtSeconds == nil)
    #expect(report.study?.firstScreenGain != nil)
    #expect(live.rows[1].job.proposal?.proposal?.pivot == .tool)
    #expect(live.rows[1].job.proposal?.proposal?.strategy == .diagnostic)
    let agent = AgentPacket(live, report: report)
    let brief = String(decoding: try JSONEncoder().encode(agent), as: UTF8.self)
    #expect(!brief.contains("messages") && !brief.contains("trace") && !brief.contains("/Users/"))
    let proposal = try StudioProposal.parse(JSONEncoder().encode(agent.template))
    #expect(proposal.schema == 3)
    let reviewed = try proposal.reviewed(
        for: live.plan.options.source, available: live.plan.device.available)
    #expect(reviewed.tuning != nil && reviewed.protectedRun)
}

@Test func invalidTraceAndUnsupportedRuntimeAreRejected() throws {
    let o = options3()
    let trial = try ParameterSpace(o).trial(2)
    #expect(throws: AppFailure.self) { try EvidenceChecks.verify(nil, for: trial) }
    #expect(throws: AppFailure.self) {
        try EvidenceChecks.verify(
            RequestTrace(policy: "apex", concise: false, effort: "low"), for: trial)
    }
    var p = experiment(o)
    p.toolIDs = []
    #expect(throws: AppFailure.self) { try p.validate() }
    p = experiment(o)
    p.options.backends = [.llama]
    #expect(throws: AppFailure.self) { try p.validate() }
}

@Test func balancedTraversalExercisesWholeRegistryWithoutDuplicates() throws {
    var o = StudioOptions.adaptive
    o.protectedRun = false
    let a = try generated(o, .flat)
    let b = try generated(o, .flat)
    try a.validate()
    #expect(a.rows.map(\.job) == b.rows.map(\.job))
    #expect(Set(a.measured.map(\.index)).count == a.measured.count)
    #expect(a.rows[0].job.trial.profile.discovery == nil)
    #expect(a.at(.pilot).prefix(3).allSatisfy { $0.job.proposal?.proposal?.costClass != .build })
    let scheduler = try Orchestrator(a)
    #expect(scheduler.stop != .plateau || scheduler.untested.isEmpty)
}

@Test func rejectImpossibleTimingsBeforeComputingNextBid() throws {
    var run = try generated(options3(), .retry)
    let pilot = try #require(run.at(.pilot).first)
    let index = try #require(run.rows.firstIndex { $0.job == pilot.job })
    func replace(_ measurement: TrialResult, _ setup: Double, _ timings: ExecutionCost?) -> StudioRow {
        StudioRow(
            job: pilot.job, result: measurement, setupSeconds: setup, thermal: "nominal", power: "AC",
            lowPower: false, execution: timings)
    }
    run.rows[index] = replace(
        pilot.result, 1e80, ExecutionCost(build: 0, activation: 1e80, warmup: 0, reused: false))
    #expect(throws: AppFailure.self) { try run.validate() }
    var damaged = pilot.result
    damaged.samples[0].trace?.engineSeconds = 200
    run.rows[index] = replace(damaged, pilot.setupSeconds, pilot.execution)
    #expect(throws: AppFailure.self) { try run.validate() }
    run.rows[index] = pilot
    try run.validate()
}

@Test func version31ReplayAndControlledCutsRemainIndependent() throws {
    var o = options3()
    o.planner = .efficient
    o.budget = 12
    o.finalists = 2
    let a = try generated(o, .retry)
    let b = try generated(o, .retry)
    #expect(a.rows.map(\.job) == b.rows.map(\.job))
    #expect(a.at(.pilot).count == 12)
    #expect(a.at(.cut).count == 4)
    #expect(a.at(.check).count == 2)
    #expect(try a.report().winner != nil)
    #expect(try generated(o, .toolLoss).report().winner == nil)
    var prefix = a
    prefix.finished = false
    prefix.rows = Array(a.rows.prefix(13))
    let cut = Racing(run: prefix).shortlist(.pilot, limit: 4)
    #expect(cut == Racing(run: a).shortlist(.pilot, limit: 4))
    #expect(try prefix.next() == a.rows[13].job)
    let copy = try JSONDecoder().decode(Campaign.self, from: JSONEncoder().encode(a))
    #expect(copy.plan.options.planner == .efficient)
    try copy.validate()
    var old = copy.plan
    old.options.planner = nil
    #expect(try old.context() != copy.plan.context())
    let forged = Campaign(plan: old, prior: [], rows: copy.rows, finished: true)
    #expect(throws: AppFailure.self) { try forged.validate() }
}
@Test func largeMixedSpaceReplayUnderLimitedBudget() throws {
    var o = StudioOptions.current
    o.budget = 12
    o.protectedRun = false
    let a = try generated(o, .memory)
    let domain = try Domain(o)
    #expect(domain.count == 591360)
    #expect(a.measured.allSatisfy { domain.admits($0.index) })
    #expect(Set(a.measured.map(\.index)).count == 12)
    #expect(try !a.report().agentReview)
    try a.validate()
}
@Test func rejectsUnmatchedComparisonAndDuplicateProbes() throws {
    let lines = BenchmarkResult.methods.map {
        BenchmarkRecord(
            method: $0, terrain: "A", instance: 0, optimum: 1, selected: 1, found: 1, seconds: 60,
            pilots: 2, stopsEarly: false, order: [0, 1])
    }
    let good = try BenchmarkResult(lines, raw: Data(), title: "Unit", expected: 1, budget: 2)
    #expect(good.scores[0].recovered == 1)
    #expect(throws: AppFailure.self) {
        try BenchmarkResult(Array(lines.dropLast()), raw: Data(), title: "Unit", expected: 1, budget: 2)
    }
    #expect(throws: AppFailure.self) {
        try BenchmarkResult(lines.reversed(), raw: Data(), title: "Unit", expected: 1, budget: 2)
    }
    var bad = lines
    bad[0] = BenchmarkRecord(
        method: "3.4", terrain: "A", instance: 0, optimum: 1, selected: 1, found: 1, seconds: 60,
        pilots: 2, stopsEarly: false, order: [1, 1])
    #expect(throws: AppFailure.self) {
        try BenchmarkResult(bad, raw: Data(), title: "Unit", expected: 1, budget: 2)
    }
}

@Test func independentScreenSpreadsIdenticalPilotTimings() throws {
    var options = options3()
    options.planner = .efficient
    let campaign = try generated(options)
    var screen = Campaign(plan: campaign.plan, prior: [])
    let pilots = campaign.at(.pilot)
    for (row, duration) in zip(pilots, [1.4, 0.7, 0.701, 0.95]) {
        let measurements = row.result.samples.map { sample in
            TrialSample(
                prompt: sample.prompt, pass: 0, correct: true, seconds: duration,
                firstText: 0.3, peakGiB: 17, decodeRate: 67, thermal: "nominal")
        }
        screen.rows.append(
            StudioRow(
                job: row.job, result: TrialResult(trial: row.job.trial, samples: measurements),
                setupSeconds: 1, thermal: "nominal", power: "AC", lowPower: false))
    }
    let race = Racing(run: screen)
    #expect(race.shortlist(.pilot, limit: 2) == [pilots[1].job.index, pilots[3].job.index])
    #expect(!race.shortlist(.pilot, limit: 4).contains(0))
    #expect(race.shortlist(.pilot, limit: 0).isEmpty)
}

@Test func continuationUsesHeldOutTimingsAndPreservesReplay() throws {
    var options = StudioOptions.current
    options.planner = .cautious
    options.axes = [.routing, .cache, .gpu, .state, .verification]
    options.budget = 32
    let run = try generated(options, .flat)
    let space = try Domain(options).space
    let samples = Array(run.measured.prefix(24))
    #expect(samples.count >= 12)
    #expect(!Predictability.uncertain(samples, space: space))
    // The held-out probes alternate in time despite identical features.
    var conflict = Array(repeating: try #require(samples.first), count: 24)
    for i in conflict.indices { conflict[i].seconds = i.isMultiple(of: 2) ? 8 : 16 }
    #expect(Predictability.uncertain(conflict, space: space))
    let copy = try JSONDecoder().decode(Campaign.self, from: JSONEncoder().encode(run))
    #expect(copy.plan.options.planner == .cautious)
    try copy.validate()
    #expect(try copy.report().winner == nil)
}

@Test func newPlannerPreservesEvidenceBoundariesAndHistoricalReplay() throws {
    for revision in [SearchRevision.adaptive, .guarded] {
        var options = options3()
        options.planner = revision
        options.budget = 12
        options.finalists = 3
        let run = try generated(options, .retry)
        let checkpoint = try JSONDecoder().decode(Campaign.self, from: JSONEncoder().encode(run))
        let winner = try checkpoint.report().winner
        #expect(winner != nil)
        #expect(try generated(options, .toolLoss).report().winner == nil)
        #expect(checkpoint.plan.options.planner == revision)
        for i in run.rows.indices {
            var prefix = checkpoint
            prefix.finished = false
            prefix.rows = Array(prefix.rows.prefix(i))
            #expect(try prefix.next() == run.rows[i].job)
        }
        var previous = checkpoint.plan
        previous.options.planner = .efficient
        #expect(try previous.context() != checkpoint.plan.context())
    }
}

@Test func recipesUseSemanticsAndDisabledBuildsStayDisabled() throws {
    var o = StudioOptions.current
    o.axes = [.weights, .routing, .cache]
    o.budget = 8
    o.protectedRun = false
    let trial = try generated(o, .faster)
    let space = try Domain(o).space
    let model = FactorModel(
        [try #require(trial.measured.first)], space: space, goals: trial.plan.goals, interaction: 0.15,
        sharing: 1)
    let original = model.predict(space.features(0))
    #expect(original.unexplained < model.predict(space.features(8)).unexplained)
    let idx = try #require(
        (0..<space.count).first {
            (try? space.trial($0).profile.discovery?.target) == StudioAxis.mixes.first
        })
    var observed = try #require(trial.measured.first)
    observed.index = idx
    let fitted = FactorModel(
        [observed], space: space, goals: trial.plan.goals, interaction: 0.15, sharing: 1)
    let step = idx
    #expect(
        fitted.predict(space.features(2 * step)).unexplained
            < fitted.predict(space.features(10 * step)).unexplained)
    o.tuning?.permitEdits = false
    let fixed = try generated(o, .memory)
    #expect(fixed.at(.pilot).allSatisfy { $0.job.trial.profile.discovery?.target == nil })
    try fixed.validate()
}

@Test func shortSearchUsesSameDecisionsAs31() throws {
    for cap in [4, 8] {
        var o = options3()
        o.budget = cap
        o.planner = .efficient
        let old = try generated(o, .retry)
        o.planner = .adaptive
        let new = try generated(o, .retry)
        #expect(new.rows.map(\.job) == old.rows.map(\.job))
    }
}

@Test func observedRoundsAreFrozenReplayableAndProtected() throws {
    var o = options3()
    o.planner = .observed
    o.extendedControls = true
    let run = try generated(o)
    let restored = try JSONDecoder().decode(Campaign.self, from: JSONEncoder().encode(run))
    try restored.validate()
    let design = try #require(run.plan.design)
    #expect(run.screeningLimit(.check) == PilotDeadline.seconds)
    #expect(run.screeningLimit(.final) == nil)
    #expect(run.screeningLimit(.opening) == nil)
    #expect(Set(design.pool.map(\.q)).count == 80)
    var ids = Set<String>()
    for stage in [Stage.pilot, .cut, .check] {
        let round = run.at(stage)
        let questions = try #require(round.first?.job.screen)
        #expect(questions == design.questions(for: stage, in: run.rows))
        #expect(round.allSatisfy { $0.job.screen == questions })
        #expect(questions.contains { $0.contains("-tools-") })
        #expect(ids.isDisjoint(with: questions))
        ids.formUnion(questions)
    }
    #expect(ids.count == 20)
    #expect(ids.isDisjoint(with: run.plan.finalIDs))
    #expect(run.rows.filter { $0.job.stage.full }.allSatisfy { $0.job.screen == nil })
    let pilot = try #require(run.at(.pilot).first)
    let failing = pilot.result.samples.map {
        TrialSample(
            prompt: $0.prompt, pass: 0, correct: false, seconds: 1, firstText: 0.2, peakGiB: 12,
            decodeRate: nil, thermal: "nominal")
    }
    let loss = StudioRow(
        job: pilot.job, result: TrialResult(trial: pilot.job.trial, samples: failing),
        setupSeconds: 1, thermal: "nominal", power: "AC", lowPower: false)
    #expect(design.questions(for: .cut, in: [loss]) != design.questions(for: .cut, in: [pilot]))
    var forged = restored
    let index = try #require(forged.rows.firstIndex { $0.job.stage == .cut })
    let row = forged.rows[index]
    var job = row.job
    job.screen = [run.plan.finalIDs[0]]
    forged.rows[index] = StudioRow(
        job: job, result: row.result, setupSeconds: 1, thermal: "nominal", power: "AC", lowPower: false)
    #expect(throws: AppFailure.self) { try forged.validate() }
}

@Test func capabilityDependentControlsAndRequestReuse() throws {
    var o = StudioOptions.current
    o.backends = [.tuned]
    o.axes = [.cache, .allowance]
    let space = try Domain(o).space
    #expect(space.count == 9)
    let base = try space.trial(0).profile
    let half = try space.trial(3).profile
    let wide = try space.trial(2).profile
    #expect(base.resident == half.resident)
    #expect(base.key != half.key)
    #expect(half.deployment?.allowance == 50)
    #expect(base.resident != wide.resident)
    let d = try #require(wide.deployment)
    let args = try d.backend.adapter.arguments(wide, d, URL(fileURLWithPath: "/tmp"))
    #expect(args[2] == "bf16")
    var invalid = d
    invalid.allowance = 51
    #expect(throws: AppFailure.self) { try invalid.validate(wide) }
    o.axes.append(.effort)
    let domain = try Domain(o)
    for id in 0..<domain.space.count where domain.admits(id) {
        let trial = try domain.space.trial(id)
        #expect(trial.effort != .none || trial.profile.deployment?.allowance == nil)
    }
    o.source = .imported(
        ModelAsset(
            id: String(repeating: "1", count: 64), family: "test", gguf: true,
            splash: false, nvfp4: false, recurrent: false))
    o.backends = [.llama]
    o.axes.append(.microbatch)
    let metal = try Domain(o).space
    #expect(metal.count == 2)
    let p = try metal.trial(1).profile
    let deploy = try #require(p.deployment)
    let params = try deploy.backend.adapter.arguments(p, deploy, URL(fileURLWithPath: "/tmp"))
    #expect(params.last == "64")
}

@Test func pairedTimingLimitsOutliersAndRequiresIdenticalInputs() throws {
    let trial = try ParameterSpace(options3()).trial(0)
    func sample(_ i: Int, _ seconds: Double) -> TrialSample {
        TrialSample(
            prompt: String(i), pass: 0, correct: true, seconds: seconds, firstText: 0.1, peakGiB: 10,
            decodeRate: nil, thermal: "nominal")
    }
    let base = TrialResult(trial: trial, samples: (0..<8).map { sample($0, 1) })
    var spike = base
    spike.samples[7] = sample(7, 21)
    let pair = try #require(MatchedSample(spike, against: base, goals: Experiment()))
    #expect(pair.rawRatio > pair.discoveryRatio && pair.discoveryRatio > pair.ratio)
    #expect(pair.ratio < 1.02)
    #expect(MatchedSample(base, against: base, goals: Experiment())?.robustWeight == 0)
    spike.samples.reverse()
    #expect(MatchedSample(spike, against: base, goals: Experiment()) == nil)
    var trace = RequestTrace(policy: Routing.apex.rawValue, concise: false, effort: "low")
    trace.firstReasoning = -1
    #expect(!trace.valid)
    trace.firstReasoning = 0.1
    trace.allowance = 49
    #expect(!trace.valid)
}

@Test func screeningTimeoutIsCensoredAndCannotValidate() throws {
    var o = options3()
    o.planner = .observed
    let run = try generated(o)
    func partial(_ stage: Stage, seconds: Double) throws -> Campaign {
        let i = try #require(run.rows.firstIndex { $0.job.stage == stage })
        var copy = run
        copy.finished = false
        copy.rows = Array(run.rows.prefix(i))
        let row = run.rows[i]
        var result = row.result
        result.samples[0] = TrialSample(
            prompt: result.samples[0].prompt, pass: 0, correct: false,
            seconds: seconds, firstText: seconds, peakGiB: 12, decodeRate: nil, thermal: "nominal",
            emptyAnswer: true, deadline: true)
        copy.rows.append(
            StudioRow(
                job: row.job, result: result, setupSeconds: 1, thermal: "nominal",
                power: "AC", lowPower: false, execution: row.execution))
        return copy
    }
    let timed = try partial(.cut, seconds: 31)
    try timed.validate(allowPartial: true)
    #expect(ObservationSummary(timed).capped == 1)
    #expect(!Racing(run: timed).shortlist(.cut, limit: 3).contains(timed.rows.last!.job.index))
    #expect(throws: AppFailure.self) { try partial(.cut, seconds: 5).validate(allowPartial: true) }
    #expect(throws: AppFailure.self) { try partial(.final, seconds: 60).validate(allowPartial: true) }
}

@Test func repeatEvidenceIsLocalToTheSameBankAndTrial() throws {
    var o = options3()
    o.protectedRun = false
    o.planner = .observed
    let earlier = try generated(o)
    var prior = try Experience.history(experiment(o), from: [earlier])
    #expect(prior.count == 4 && prior.allSatisfy { $0.previousHits == UInt8.max })
    let index = try #require(prior.firstIndex { $0.index == 0 })
    prior[index].previousHits = 254
    let row = try #require(earlier.at(.pilot).first)
    let signal = RepeatEvidence(rows: [row], prior: prior)
    #expect(signal.pairs == 8 && signal.flips == 1)
    #expect(signal.confidence(row.result.samples[0].prompt) == 0.5)
    #expect(signal.confidence(row.result.samples[1].prompt) == 1)
    #expect(signal.confidence("unseen") == 1)
    let next = try generated(o, .flat, prior: prior)
    try next.validate()
    #expect(ObservationSummary(next).changedAnswers == 1)
    o.seed += 1
    #expect(try Experience.history(experiment(o), from: [earlier]).isEmpty)
}

@Test func crossoverReplaysWithFreshQuestionsAndRejectsTampering() throws {
    var o = options3()
    o.planner = .controlled
    o.comparison = .always
    let run = try generated(o)
    let decoded = try JSONDecoder().decode(Campaign.self, from: JSONEncoder().encode(run))
    try decoded.validate()
    let rows = run.at(.crossover)
    #expect(rows.count == 4)
    let order = rows.map(\.job.index)
    #expect(order == Array(order.reversed()) && Set(order).count == 2)
    #expect(rows.compactMap(\.job.block) == [0, 1, 2, 3])
    let keys = try #require(rows.first?.job.screen)
    #expect(keys.count == 8)
    #expect(rows[1].job.screen == keys)
    #expect(rows[2].job.screen == Array(keys.reversed()))
    #expect(rows[3].job.screen == rows[2].job.screen)
    let rest = run.rows.filter { $0.job.stage != .crossover }.flatMap(\.result.samples).map(\.prompt)
    #expect(Set(keys).isDisjoint(with: rest))
    #expect(try decoded.report().study?.controlled?.estimate?.questions == 8)
    #expect(try decoded.report().checks.first?.comparisons.count == 3)
    #expect(try generated(o, .toolLoss).report().winner == nil)
    let index = try #require(run.rows.firstIndex { $0.job.stage == .crossover })
    for i in index..<(index + 4) {
        var prefix = run
        prefix.rows = Array(run.rows.prefix(i))
        prefix.finished = false
        try prefix.validate(allowPartial: true)
        #expect(try prefix.next() == run.rows[i].job)
    }
    var forged = run
    forged.rows.swapAt(index, index + 1)
    #expect(throws: AppFailure.self) { try forged.validate() }
    var changed = rows[0].job
    changed.block = 3
    forged.rows[index] = .init(
        job: changed, result: rows[0].result, setupSeconds: 1, thermal: "nominal", power: "AC",
        lowPower: false, execution: rows[0].execution)
    #expect(throws: AppFailure.self) { try forged.validate() }
    o.comparison = .off
    let original = try generated(o)
    #expect(original.at(.crossover).isEmpty)
    #expect(run.at(.pilot).map(\.job) == original.at(.pilot).map(\.job))
    o.comparison = .automatic
    #expect(try generated(o, .flat).at(.crossover).isEmpty)
    o.comparison = .always
    o.tuning?.minutes = 1
    #expect(try generated(o).at(.crossover).isEmpty)
}

@Test func pairedBandsRespectQuestionClustersAndOrder() throws {
    let space = try ParameterSpace(options3())
    let a = try space.trial(0)
    let b = try space.trial(1)
    func result(_ trial: Trial, _ t: Double, _ miss: Int = -1) -> TrialResult {
        let samples = (0..<8).map { i in
            TrialSample(
                prompt: String(i), pass: 0, correct: i != miss, seconds: t, firstText: 0.1,
                peakGiB: 12, decodeRate: 50, thermal: "nominal")
        }
        return TrialResult(trial: trial, samples: samples)
    }
    let base = result(a, 2)
    let fast = result(b, 1)
    let goals = Experiment()
    let good = try #require(PairedEstimate(orders: [(base, fast), (base, fast)], goals: goals))
    #expect(good.questions == 8 && good.consistentGain)
    #expect(abs(good.timePercent.median + 50) < 1e-8)
    #expect(abs(good.utility.nominal - 238.0 / 256) < 1e-10)
    #expect(abs(good.lossRiskUpper - (1 - pow(0.05, 1.0 / 8))) < 1e-9)
    let drift = try #require(PairedEstimate(orders: [(base, fast), (base, result(b, 4))], goals: goals))
    #expect(abs(drift.timePercent.median) < 1e-8 && !drift.consistentGain)
    let loss = try #require(
        PairedEstimate(orders: [(base, fast), (base, result(b, 1, 3))], goals: goals))
    #expect(loss.losses == 1 && loss.changed == 1 && !loss.consistentGain)
    var partial = fast
    partial.samples[0].deadline = true
    #expect(PairedEstimate(orders: [(base, partial)], goals: goals) == nil)
    partial = fast
    partial.samples.reverse()
    #expect(PairedEstimate(orders: [(base, partial)], goals: goals) == nil)
    let tail = MedianBand([-99, -2, -1, 0, 0, 1, 2, 99])
    #expect(tail.lower == -2 && tail.upper == 2)
}

@Test func diagnosticCrossoverCannotPromoteOrSuppressOnlyCandidate() throws {
    var o = options3()
    o.budget = 2
    o.planner = .controlled
    o.comparison = .always
    let run = try generated(o)
    let evidence = try #require(try run.report().study?.controlled)
    #expect(evidence.reference == 0 && !evidence.replace)
    #expect(run.at(.final).count == 1)
    #expect(run.at(.origin).count == 1)
    #expect(run.at(.closing).count == 1)
    o.protectedRun = false
    #expect(try generated(o).report().winner == nil)
}

@Test func researchReplaysWithoutChangingProtection() throws {
    var options = StudioOptions.current
    options.budget = 9
    options.axes = [.routing, .state, .cache, .allowance]
    let policy = ResearchProposal(
        kind: .policy, title: "Dual signal", hypothesis: "Favor utility late.",
        formula: "uncertainty 1 progress - * gain progress * + 0.08 *")
    options.research = policy
    let run = try generated(options)
    try run.validate()
    let copy = try JSONDecoder().decode(Campaign.self, from: JSONEncoder().encode(run))
    #expect(try copy.report().winner != nil)
    #expect(try generated(options, .toolLoss).report().winner == nil)
    #expect(copy.at(.opening).count == 1 && copy.at(.closing).count == 1 && copy.at(.origin).count == 1)
    #expect(copy.at(.pilot).first?.job.index == 0)
    #expect(copy.at(.final).allSatisfy { $0.result.samples.count == 212 })
    var plain = options
    plain.research = nil
    #expect(try Experience.history(experiment(plain), from: [copy]).isEmpty)
    #expect(try experiment(plain).context() != run.plan.context())
    var plan = copy.plan
    plan.options.research?.formula = "switching 0.25 *"
    let forged = Campaign(plan: plan, prior: copy.prior, rows: copy.rows, finished: true)
    #expect(throws: AppFailure.self) { try forged.validate() }
    options.protectedRun = false
    #expect(throws: AppFailure.self) { try Domain(options) }
    options.protectedRun = true
    options.method = .grid
    #expect(throws: AppFailure.self) { try Domain(options) }
}

@Test func researchAddsARealPrecisionCoordinate() throws {
    let mix = ProjectionMix(high: 9, strength: 92, family: .attention)
    let proposal = ResearchProposal(
        kind: .recipe, title: "Targeted mix", hypothesis: "Try intermediate precision.", recipe: mix)
    var options = StudioOptions.current
    options.axes = [.weights, .routing]
    options.budget = 10
    let original = try Domain(options)
    options.research = proposal
    let domain = try Domain(options)
    #expect(domain.count > original.count)
    let index = try #require(domain.space.researchIndex)
    let trial = try domain.space.trial(index)
    #expect(trial.profile.discovery?.target == mix)
    #expect(trial.profile.discovery?.buildArguments == ["9", "92", "attention", "0"])
    #expect(original.translate(index, from: domain.space) == nil)
    let run = try generated(options)
    try run.validate()
    #expect(run.at(.pilot)[1].job.trial == trial)
    let model = ResponseModel(space: domain.space, history: run.measured, goals: run.plan.goals)
    #expect(model.predict(domain.space.features(index)).utility.isFinite)
    options.tuning?.permitEdits = false
    #expect(throws: AppFailure.self) { try Domain(options) }
    options.tuning?.permitEdits = true
    options.source = .imported(
        .init(
            id: String(repeating: "b", count: 64), family: "other", gguf: false, splash: true,
            nvfp4: true, recurrent: true))
    #expect(throws: AppFailure.self) { try Domain(options) }
}

@Test func onlyExplicitPilotSummariesCrossTheResearchBoundary() throws {
    let run = try generated(options3())
    let snapshot = try ResearchSnapshot(run: run, report: run.report())
    let data = try JSONEncoder().encode(snapshot)
    let payload = String(decoding: data, as: UTF8.self)
    #expect(snapshot.pilots.count == run.at(.pilot).count)
    for s in [
        "app-0", "outside-80", "prompt", "/Users/", "trace", "finalIDs", "suiteHash", "engineHash",
        "modelHash",
    ] {
        #expect(!payload.contains(s))
    }
    let folder = URL(filePath: FileManager.default.currentDirectoryPath).appending(
        path: ".build/" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let shelf = ResearchShelf(folder: folder)
    #expect(try shelf.shared() == nil)
    try shelf.publish(snapshot)
    #expect(try shelf.shared()?.pilots.count == snapshot.pilots.count)
    try shelf.publish(nil)
    #expect(try shelf.shared() == nil)
}

@Test func resumeReusesOnlyCompletedScreensBeforeTheComparison() throws {
    var options = options3()
    options.planner = .controlled
    options.comparison = .always
    let run = try generated(options)
    let start = try #require(run.rows.firstIndex { $0.job.stage == .crossover })
    let expected = run.at(.pilot) + run.at(.cut)
    #expect(!expected.isEmpty)
    for count in start...run.rows.count {
        var interrupted = run
        interrupted.finished = false
        interrupted.rows = Array(run.rows.prefix(count))
        #expect(interrupted.reusableScreens.map(\.job) == expected.map(\.job))
    }
    options.comparison = .off
    let ordinary = try generated(options)
    #expect(ordinary.reusableScreens.map(\.job.stage) == expected.map(\.job.stage) + [.check])
}
