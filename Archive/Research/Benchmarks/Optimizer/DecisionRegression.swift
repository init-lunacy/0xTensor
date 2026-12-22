import Foundation

/// Executable, deterministic expectations. Tests are deliberately independent of
/// production ranking; injected bad reports demonstrate that finalist-oracle
/// scoring cannot accidentally masquerade as a recommendation measurement.
enum DecisionRegression {
    static func run() throws -> [String: DecisionMetrics] {
        func require(_ value: Bool, _ message: String) throws {
            guard value else { throw AppFailure("Decision regression: " + message) }
        }
        let world = try Landscape(decisionFixture: true)
        let plan = world.plan(method: .grid, revision: nil, budget: 4, minutes: 0, seed: 42)
        var run = Campaign(plan: plan, prior: [])
        var simulator = Simulator(world)
        while let job = try run.next() { run.rows.append(simulator.measure(job, plan: plan)) }
        run.finished = true
        // Same persisted representation consumed by the CLI replay and app.
        let data = try JSONEncoder().encode(run)
        run = try JSONDecoder().decode(Campaign.self, from: data)
        let report = try run.report()
        let actual = DecisionMetrics.evaluate(run, world: world)
        let expectedBest = world.table[1]!.value - world.table[0]!.value
        try require(actual.recommendationID == 1 && actual.status == "recommend", "clear win not selected")
        try require(abs((actual.actualGain ?? -1) - expectedBest) < 1e-9, "incorrect actual gain")
        try require(actual.bestFeasibleID == 1 && actual.bestReachedID == 1, "enumerated oracle changed")
        try require(actual.measuredSettings == 4 && actual.allInSeconds == simulator.total, "coverage or paid cost lost")
        let finals = run.at(.final).map(\.job.index)
        let wrongID = finals.first { $0 != 1 }!
        let wrongReport = CampaignReport(
            frontier: report.frontier, coverage: report.coverage, total: report.total,
            checks: report.checks, winner: try world.domain.space.trial(wrongID), unstable: false,
            summary: "Deliberately wrong verdict for harness regression", outstandingAxes: [],
            agentReview: false, methods: [], persistentMisses: [])
        let wrong = DecisionMetrics.evaluate(run, world: world, reportOverride: wrongReport)
        try require(wrong.wrongPick && wrong.selectionLoss! > 0, "harness accepted a deliberately wrong finalist")
        try require(wrong.actualGain! < expectedBest && wrong.bestReachedGain == actual.bestReachedGain,
                    "actual recommendation collapsed into best finalist")
        // A valid but thermally unstable campaign must abstain despite a fast finalist.
        let first = run.rows[0]
        run.rows[0] = StudioRow(job: first.job, result: first.result,
            setupSeconds: first.setupSeconds, thermal: "serious", power: first.power,
            lowPower: first.lowPower, execution: first.execution)
        let abstain = DecisionMetrics.evaluate(run, world: world)
        try require(abstain.abstained && abstain.actualGain == 0 && abstain.missedImprovement,
                    "abstention incorrectly credited finalist gain")
        try require(abstain.selectionLoss == expectedBest && abstain.timeToUsefulRecommendation == nil,
                    "abstention lost opportunity or claimed time to useful gain")
        run.rows.removeLast()
        let invalid = DecisionMetrics.evaluate(run, world: world)
        try require(invalid.invalidRecommendation && invalid.actualGain == nil && !invalid.abstained,
                    "invalid replay counted as a free keep tie")
        let impossibleWorld = try Landscape(decisionFixture: true, peak: 23)
        var impossibleRun = Campaign(plan: plan, prior: [])
        var impossibleSimulator = Simulator(impossibleWorld)
        while let job = try impossibleRun.next() {
            impossibleRun.rows.append(impossibleSimulator.measure(job, plan: plan))
        }
        impossibleRun.finished = true
        let impossible = DecisionMetrics.evaluate(impossibleRun, world: impossibleWorld)
        try require(!impossible.baselineFeasible && impossible.noFeasibleSetting && impossible.actualGain == nil,
                    "infeasible baseline credited as zero-cost feasible keep")
        let falseApproval = DecisionMetrics.evaluate(impossibleRun, world: impossibleWorld, reportOverride: report)
        try require(falseApproval.falseApproval && falseApproval.invalidRecommendation && falseApproval.actualGain == nil,
                    "infeasible recommendation credited as valid benefit")
        let prior = Cell(hits: 105, seconds: 2, peak: 16, bias: 0, retries: false, error: 0)
        var swapped = Cell(hits: 105, seconds: 1, peak: 16, bias: 0, retries: false, error: 0)
        swapped.phase = 1
        try require(!DecisionMetrics.feasible(swapped, base: prior, goals: plan.goals),
                    "independent evaluator missed same-total identity swap")
        try historicalCounterexamples()
        return ["noFeasibleSetting": impossible, "falseApproval": falseApproval,"clearWin": actual, "wrongFinalist": wrong, "abstention": abstain, "invalidReplay": invalid]
    }

    private static func historicalCounterexamples() throws {
        func row(_ trial: Trial, peak: Double = 20, first: Double = 0.4,
                 seconds: Double = 2, miss: Int? = nil) -> TrialResult {
            var samples = [TrialSample]()
            for pass in 0..<2 {
                for position in 0..<106 {
                    let i = ProbeOrder.index(position, pass: pass, count: 106)
                    samples.append(TrialSample(prompt: (i < 14 ? "app-" : "item-") + String(i),
                        pass: pass, correct: miss != i, seconds: seconds, firstText: first,
                        peakGiB: peak, decodeRate: 60, thermal: "nominal"))
                }
            }
            return TrialResult(trial: trial, samples: samples)
        }
        let base = AutoSelection.baseline
        let candidate = Trial(profile: Profile(routing: .apex), effort: .auto)
        var goal = Experiment()
        goal.corpus = .combined
        goal.repetitions = 2
        goal.quality = 0; goal.firstText = 0; goal.latency = 0; goal.memory = 100
        func check(_ label: String, _ a: TrialResult, _ b: TrialResult, _ expected: Bool) throws {
            let gate = PairedEvidence(b, against: a, label: "Control", plan: goal,
                                      seed: 314159, toolIDs: ["item-25"])
            guard gate.passes == expected else { throw AppFailure("Historical gate changed: " + label) }
        }
        try check("memory-only", row(base), row(candidate, peak: 16), false)
        goal.memory = 0; goal.firstText = 100
        try check("first-text-only", row(base), row(candidate, first: 0.2), false)
        goal.firstText = 0; goal.latency = 100; goal.minimumAccuracy = 95
        try check("protected-ID swap (legacy aggregate behavior)", row(base, miss: 0),
                  row(candidate, seconds: 1.8, miss: 1), true)
    }
}
