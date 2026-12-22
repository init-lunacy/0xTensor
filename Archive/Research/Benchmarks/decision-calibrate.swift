import Foundation

@main enum DecisionCalibrationBench {
    struct Scenario: Codable {
        let family, objective: String
        let gain: Double
        let seed: UInt64
        var lostID = false
        var amplitude: Double {
            switch family { case "task": 0.12; case "launch": 0.04; default: 0 }
        }
    }
    struct Row: Codable {
        let scenario: Scenario
        let policy, outcome, reason: String
        let approved, falseApproval, guardViolation: Bool
        let incrementalBenefit, seconds: Double
        let replies, blocks: Int
        let maximumSeconds, maximumReplies: Int
        let screens: [TuneScreen]?
    }
    struct Stability: Codable {
        let scenario: Scenario
        let draws1000, draws10000: TuneComparison
        let accepts1000, accepts10000: Bool
    }
    static func unit(_ x: UInt64) -> Double {
        var rng = StudioRandom(state: x)
        return Double(rng.next() >> 11) / 9_007_199_254_740_992
    }
    static func fixture(version: Int, objective: String) throws -> Campaign {
        let hash = String(repeating: "b", count: 64)
        let source = StudioSource.imported(ModelAsset(id: hash, family: "fixture", gguf: true,
            splash: false, nvfp4: false, recurrent: false))
        var profile = Profile(weights: source.weights, routing: .apex)
        profile.deployment = Deployment(source: source, backend: .llama)
        let baseline = Trial(profile: profile, effort: .auto)
        var preferences = TunePreferences()
        preferences.explore = false
        preferences.minutes = 60
        if objective == "firstText" { preferences.completion = 0; preferences.firstText = 100 }
        let intent = try TuneIntent(baseline: baseline, preferences: preferences)
        let proof = try ProfileProof(baseline: baseline,
            goal: objective == "firstText" ? .firstText : .completion, explore: false)
        // Same one alternative, full 660-reply/6-launch schedule and 3600-second
        // external maximum for both versions. Actual expenditures may differ.
        guard Set(intent.candidates) == Set(proof.candidates), intent.replyLimit == proof.replyLimit else {
            throw AppFailure("Calibration arms have different supported settings or reply budgets.")
        }
        let device = DeviceStamp(chip: "Virtual calibration", system: "paired finite workload",
            engineHash: hash, modelHash: hash, cores: 10, gpuCores: 10, bytes: 24 << 30,
            lowPower: false, power: "AC", available: [.llama])
        let plan = CampaignPlan(version: version, options: version == 5 ? intent.options : proof.options,
            goals: intent.goals, device: device, bankHash: hash, suiteHash: hash,
            finalIDs: (0..<106).map { ($0 < 14 ? "app-" : "case-") + String($0) },
            toolIDs: ["case-15"], proof: version == 4 ? proof : nil, intent: version == 5 ? intent : nil)
        try plan.validate()
        return Campaign(plan: plan, prior: [])
    }
    static func measure(_ job: JobSpec, in run: Campaign, scenario: Scenario) -> StudioRow {
        let base = run.plan.intent?.baseline ?? run.plan.proof!.baseline
        let candidate = job.trial != base
        let stageSalt: UInt64
        switch job.stage {
        case .pilot: stageSalt = UInt64(run.rows.count + 1) * 1999
        case .opening: stageSalt = 11003
        case .final: stageSalt = 22003
        default: stageSalt = 33013
        }
        let launch = scenario.family == "launch"
            ? (unit(scenario.seed &+ stageSalt) - 0.5) * 0.08 : 0
        var samples = [TrialSample]()
        for pass in 0..<job.stage.passes {
            for position in job.stage.range {
                let id = job.stage.full ? ProbeOrder.index(position, pass: pass, count: 106) : position
                let prompt = job.stage.full ? run.plan.finalIDs[id] : AdaptiveScreen.ids[id]
                let difficulty = 0.7 + 0.6 * unit(UInt64(id) &* 701 &+ scenario.seed)
                // Both orders retain the same task perturbation. They are not
                // treated as independent observations by either production report.
                let jitter = (unit(scenario.seed &+ UInt64(id) &* 997 &+ 719) - 0.5) * scenario.amplitude
                let gain = candidate ? scenario.gain + jitter : 0
                let completion = 2 * difficulty * (scenario.objective == "completion" ? 1 - gain + launch : 1 + launch)
                let first = 0.4 * difficulty * (scenario.objective == "firstText" ? 1 - gain + launch : 1 + launch)
                let correct = !(candidate && scenario.lostID && job.stage.full && id == 0 && pass == 1)
                var sample = TrialSample(prompt: prompt, pass: pass, correct: correct,
                    seconds: completion, firstText: first, peakGiB: 16, decodeRate: 60,
                    thermal: "nominal")
                var trace = RequestTrace(policy: job.trial.profile.routing.rawValue,
                    concise: job.trial.profile.deployment?.concise == true,
                    effort: job.trial.effort == .auto ? "high" : job.trial.effort.rawValue)
                trace.engineSeconds = completion * 0.9
                trace.firstVisible = first
                sample.trace = trace
                sample.visibleSeconds = first
                samples.append(sample)
            }
        }
        let provider = ProviderSettings(provider: "llama.cpp", verification: "native-startup",
            prefix_cache_policy: "disabled-for-proof", threads: job.trial.profile.deployment?.threads,
            threads_batch: job.trial.profile.deployment?.threads)
        return StudioRow(job: job, result: TrialResult(trial: job.trial, samples: samples),
            setupSeconds: 3, thermal: "nominal", power: "AC", lowPower: false,
            execution: ExecutionCost(build: 0, activation: 2, warmup: 1, reused: false), provider: provider)
    }
    static func execute(_ scenario: Scenario, version: Int) throws -> Row {
        var run = try fixture(version: version, objective: scenario.objective)
        while let job = try run.next() { run.rows.append(measure(job, in: run, scenario: scenario)) }
        run.finished = true
        // Exercise the persisted production consumer, including exact job replay,
        // provider receipts and result validation, before evaluating any verdict.
        run = try JSONDecoder().decode(Campaign.self, from: JSONEncoder().encode(run))
        let report = try run.report()
        let approved = report.winner != nil
        let outcome = report.tuning?.outcome.rawValue ?? report.proofResult?.outcome.rawValue ?? "Unknown"
        let total = run.rows.reduce(0) { $0 + $1.cost }
        let replies = run.rows.reduce(0) { $0 + $1.result.samples.count }
        guard total <= 3600, replies <= 660 else { throw AppFailure("Calibration exceeded equal maximum budget.") }
        return Row(scenario: scenario, policy: "v\(version)", outcome: outcome, reason: report.summary,
            approved: approved, falseApproval: approved && (scenario.gain <= 0 || scenario.lostID),
            guardViolation: approved && scenario.lostID,
            incrementalBenefit: approved ? scenario.gain : 0, seconds: total, replies: replies,
            blocks: run.rows.count, maximumSeconds: 3600, maximumReplies: 660,
            screens: report.tuning?.screens)
    }
    static func emit<T: Encodable>(_ value: T) throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        FileHandle.standardOutput.write(try encoder.encode(value) + Data([10]))
    }
    static func stability(_ scenario: Scenario) throws -> Stability {
        let run = try fixture(version: 5, objective: scenario.objective)
        let intent = run.plan.intent!
        let a = measure(JobSpec(stage: .opening, index: 0, trial: intent.baseline), in: run, scenario: scenario).result
        let b = measure(JobSpec(stage: .final, index: 1, trial: intent.candidates[0]), in: run, scenario: scenario).result
        guard let low = TuneComparison.measure(b, against: a, plan: run.plan, draws: 1000),
              let high = TuneComparison.measure(b, against: a, plan: run.plan, draws: 10000) else {
            throw AppFailure("Cannot align stability comparison.")
        }
        func accepts(_ x: TuneComparison) -> Bool {
            x.violation == nil && x.lower > intent.preferences.floor && x.completionCostUpper <= 0
        }
        return Stability(scenario: scenario, draws1000: low, draws10000: high,
                         accepts1000: accepts(low), accepts10000: accepts(high))
    }
    static func main() {
        do { try execute() }
        catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
    static func execute() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        if args == ["stability"] || args == ["stability2"] {
            for objective in ["completion", "firstText"] {
                for gain in [0.029, 0.031] {
                    for seed in 0..<16 {
                        try emit(stability(Scenario(family: "task", objective: objective, gain: gain,
                            seed: UInt64((args == ["stability2"] ? 171_920_003 : 8_920_003) + seed * 1921))))
                    }
                }
            }
            return
        }
        let panel2 = args == ["panel2"]
        let count = panel2 ? 512 : (args.first.flatMap(Int.init) ?? 128)
        guard (1...512).contains(count) else { throw AppFailure("Choose 1...512 scenarios per stratum.") }
        for family in ["deterministic", "task", "launch"] {
            for objective in (panel2 ? ["completion"] : ["completion", "firstText"]) {
                for gain in (panel2 ? [0.0, 0.10] : [0.0, 0.029, 0.031, 0.10]) {
                    for index in 0..<count {
                        let scenario = Scenario(family: family, objective: objective, gain: gain,
                            seed: UInt64((panel2 ? 137_310_779 : 79_310_771) + index * 2341))
                        for version in [4, 5] { try emit(execute(scenario, version: version)) }
                        try emit(Row(scenario: scenario, policy: "keep", outcome: "Keep current", reason: "Fixed baseline policy",
                            approved: false, falseApproval: false, guardViolation: false, incrementalBenefit: 0,
                            seconds: 0, replies: 0, blocks: 0, maximumSeconds: 3600, maximumReplies: 660, screens: nil))
                    }
                }
            }
        }
        if panel2 {
            // Separate descriptive first-text panel. It is never pooled with the
            // predeclared 512-world completion targets or the first panel.
            for family in ["deterministic", "task", "launch"] {
                for index in 0..<64 {
                    let scenario = Scenario(family: family, objective: "firstText", gain: 0.10,
                        seed: UInt64(179_317_913 + index * 2341))
                    for version in [4, 5] { try emit(execute(scenario, version: version)) }
                }
            }
        }
        for objective in ["completion", "firstText"] {
            let loss = Scenario(family: "deterministic", objective: objective, gain: 0.10,
                                seed: panel2 ? 181_013_779 : 57_013_779, lostID: true)
            for version in [4, 5] { try emit(execute(loss, version: version)) }
        }
    }
}
