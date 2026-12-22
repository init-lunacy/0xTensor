import Foundation

@main enum ObjectivesPanel {
    struct World: Codable {
        let objective, noise, stratum: String
        let seed: UInt64
    }
    struct Record: Codable {
        let world: World
        let outcome, reason: String
        let approved, numericGate, invalidReplay: Bool
        let effects: [TuneComparison]
        let threshold, seconds: Double
        let replies, blocks: Int
        let selected: Int?
    }
    static var holdout: Bool { CommandLine.arguments.contains("holdout") || CommandLine.arguments.contains("holdout-explore") }
    static var exploring: Bool { CommandLine.arguments.contains("holdout-explore") }
    static let objectives = ["firstStrict", "firstPractical", "accuracy", "speedLoss", "speedQuality", "qualitySpeed", "timingBlend", "memory", "routing"]
    static func unit(_ seed: UInt64) -> Double {
        var rng = StudioRandom(state: seed)
        return Double(rng.next() >> 11) / 9_007_199_254_740_992
    }
    static func fixture(_ objective: String, stratum: String) throws -> Campaign {
        let hash = String(repeating: "b", count: 64)
        let source = StudioSource.imported(ModelAsset(id: hash, family: "fixture", gguf: true, splash: false, nvfp4: false, recurrent: false))
        var profile = Profile(weights: source.weights, routing: .apex)
        profile.deployment = Deployment(source: source, backend: .llama)
        let baseline = Trial(profile: profile, effort: .auto)
        var p = TunePreferences()
        p.explore = exploring; p.minutes = 60
        switch objective {
        case "firstStrict": p.completion = 0; p.firstText = 100
        case "firstPractical": p.completion = 0; p.firstText = 100; p.slowdown = 2
        case "accuracy": p.completion = 0; p.quality = 100; p.slowdown = 2
        case "speedLoss": p.lossPoints = 2
        case "speedQuality": p.completion = 80; p.quality = 20; p.lossPoints = 2
        case "qualitySpeed": p.completion = 20; p.quality = 80; p.lossPoints = 2
        case "timingBlend": p.completion = 50; p.firstText = 50
        case "memory": p.completion = 0; p.memory = 100; p.slowdown = 2
        case "routing": p.alternateRoute = .finite
        case "balanced": p.completion = 40; p.firstText = 20; p.quality = 40
        default: throw AppFailure("Unknown objective")
        }
        if holdout && ["firstPractical", "accuracy", "memory"].contains(objective) { p.slowdown = 5 }
        if holdout && objective == "qualitySpeed" { p.lossPoints = 0 }
        if stratum == "floor" { p.accuracyFloor = 100 }
        let intent = try TuneIntent(baseline: baseline, preferences: p)
        let device = DeviceStamp(chip: "Virtual objectives", system: "finite Studio106", engineHash: hash, modelHash: hash, cores: 10, gpuCores: 10, bytes: 24 << 30, lowPower: false, power: "AC", available: [.llama])
        let plan = CampaignPlan(version: 5, options: intent.options, goals: intent.goals, device: device, bankHash: hash, suiteHash: hash,
            finalIDs: (0..<106).map { ($0 < 14 ? "app-" : "case-") + String($0) }, toolIDs: ["case-15"], intent: intent)
        try plan.validate()
        return Campaign(plan: plan, prior: [])
    }
    static func measure(_ job: JobSpec, _ run: Campaign, _ w: World) -> StudioRow {
        let candidate = job.trial != run.plan.intent!.baseline
        let full = job.stage.full
        let baseSalt: UInt64 = job.stage == .opening ? 11003 : job.stage == .final ? 22003 : job.stage == .closing ? 33013 : UInt64(run.rows.count + 1) * 1999
        let salt = baseSalt &+ (holdout && job.stage == .final ? UInt64(run.at(.final).count) * 1013 : 0)
        let peakLaunch = holdout && w.noise == "launch" ? 1 + (unit(w.seed &+ salt &+ 811) - 0.5) * 0.08 : 1
        let launch = w.noise == "launch" ? (unit(w.seed &+ salt) - 0.5) * 0.08 : 0
        var samples = [TrialSample]()
        for pass in 0..<job.stage.passes {
            for position in job.stage.range {
                let id = full ? ProbeOrder.index(position, pass: pass, count: 106) : position
                var prompt = full ? run.plan.finalIDs[id] : AdaptiveScreen.ids[id]
                let difficulty = 0.7 + 0.6 * unit(w.seed &+ UInt64(id) * 701)
                let jitter = w.noise == "task" ? (unit(w.seed &+ UInt64(id) * 997 &+ 719) - 0.5) * 0.12 : 0
                let routeEffect = !holdout || w.objective != "routing" || job.trial.profile.routing != run.plan.intent!.baseline.profile.routing
                let benefit = w.stratum != "null" && routeEffect
                var completionGain = 0.0, firstGain = 0.0, peakGain = 0.0
                if candidate && benefit {
                    switch w.objective {
                    case "firstStrict", "firstPractical": firstGain = 0.20 + jitter
                    case "accuracy": break
                    case "memory": peakGain = 0.20 + jitter
                    case "timingBlend", "balanced": completionGain = 0.15 + jitter; firstGain = 0.20 + jitter
                    case "speedQuality", "qualitySpeed": completionGain = 0.20 + jitter
                    default: completionGain = 0.10 + jitter
                    }
                }
                if candidate && w.stratum == "slowdown" { completionGain = holdout ? -0.08 : -0.04 }
                // Eight screening tasks and Studio106 have intentionally distinct IDs.
                // Accuracy world exposes a real pilot gain; only the full bank has 12 gains.
                let accuracyWorld = w.objective == "accuracy" || (holdout && w.objective == "qualitySpeed")
                var correct = !(accuracyWorld && (full ? id >= 94 : id == 7))
                if candidate && benefit && accuracyWorld { correct = true }
                let lossPolicy = ["speedLoss", "speedQuality", "qualitySpeed"].contains(w.objective) && !(holdout && w.objective == "qualitySpeed")
                if candidate && benefit && lossPolicy && full && [20,21].contains(id) { correct = false }
                if candidate && full {
                    if w.stratum == "protectedLoss" && id == 0 && pass == 1 { correct = false }
                    if w.stratum == "toolLoss" && id == 15 && pass == 1 { correct = false }
                    if w.stratum == "excessLoss" && [20,21,22].contains(id) { correct = false }
                    if w.stratum == "floor" && id == 23 { correct = false }
                    if w.stratum == "lostID" && id == 23 { prompt = "unknown-id" }
                    if w.stratum == "screenLoss" && !full && id == 1 { correct = false }
                }
                if candidate && !full && w.stratum == "screenLoss" && id == 1 { correct = false }
                var factor = 1 + launch
                if full && job.stage == .closing && w.stratum == "drift" { factor *= 1.25 }
                if full && job.stage == .closing && w.stratum == "closingControl" { factor *= 0.88 }
                let seconds = 2 * difficulty * (1 - completionGain) * factor
                let first = 0.4 * difficulty * (1 - firstGain) * factor
                var sample = TrialSample(prompt: prompt, pass: pass, correct: correct, seconds: seconds, firstText: first,
                    peakGiB: 16 * (1 - peakGain) * peakLaunch, decodeRate: 60, thermal: "nominal")
                var trace = RequestTrace(policy: job.trial.profile.routing.rawValue, concise: job.trial.profile.deployment?.concise == true,
                    effort: job.trial.effort == .auto ? "high" : job.trial.effort.rawValue)
                trace.engineSeconds = seconds * 0.9; trace.firstVisible = first
                sample.trace = trace; sample.visibleSeconds = first
                if candidate && full && w.stratum == "missingFirst" { sample.visibleSeconds = nil }
                samples.append(sample)
            }
        }
        let provider = ProviderSettings(provider: "llama.cpp", verification: "native-startup", prefix_cache_policy: "disabled-for-proof",
            threads: job.trial.profile.deployment?.threads, threads_batch: job.trial.profile.deployment?.threads)
        return StudioRow(job: job, result: TrialResult(trial: job.trial, samples: samples), setupSeconds: 3, thermal: "nominal", power: "AC", lowPower: false,
            execution: ExecutionCost(build: 0, activation: 2, warmup: 1, reused: false), provider: provider)
    }
    static func execute(_ w: World) throws -> Record {
        var run = try fixture(w.objective, stratum: w.stratum)
        while let job = try run.next() { run.rows.append(measure(job, run, w)) }
        run.finished = true
        run = try JSONDecoder().decode(Campaign.self, from: JSONEncoder().encode(run))
        let seconds = run.rows.reduce(0) { $0 + $1.cost }
        let replies = run.rows.reduce(0) { $0 + $1.result.samples.count }
        guard seconds <= 3600, replies <= run.plan.intent!.replyLimit else { throw AppFailure("Budget exceeded") }
        do {
            let report = try run.report()
            guard let t = report.tuning else { throw AppFailure("Missing production tuning report") }
            let e = t.effects
            let controls = run.at(.opening) + run.at(.closing)
            let stable = controls.count == 2 && run.plan.intent!.preferences.stable(controls[0].result, controls[1].result)
            // This is a numeric eligibility readout, deliberately distinct from approval.
            // It bypasses calibration and memory reverse-order requirements only.
            let gate = stable && !e.isEmpty && e.count == 2 * run.at(.final).count && e.allSatisfy {
                $0.violation == nil && $0.lower > t.threshold && $0.completionCostUpper <= Double(run.plan.intent!.preferences.slowdown) / 100
            }
            return Record(world: w, outcome: t.outcome.rawValue, reason: report.summary, approved: report.winner != nil,
                numericGate: gate, invalidReplay: false, effects: e, threshold: t.threshold, seconds: seconds, replies: replies, blocks: run.rows.count, selected: t.finalist)
        } catch {
            if w.stratum != "lostID" { throw error }
            return Record(world: w, outcome: "Invalid replay", reason: error.localizedDescription, approved: false, numericGate: false,
                invalidReplay: true, effects: [], threshold: run.plan.intent!.preferences.floor, seconds: seconds, replies: replies, blocks: run.rows.count, selected: nil)
        }
    }
    static func main() throws {
        let n = CommandLine.arguments.dropFirst().first.flatMap(Int.init) ?? (holdout ? 512 : 160)
        guard !holdout || n == 512 else { throw AppFailure("Holdout requires its predeclared 512 worlds per stratum") }
        guard (1...512).contains(n) else { throw AppFailure("Count must be 1...512") }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        func emit(_ w: World) throws { FileHandle.standardOutput.write(try encoder.encode(execute(w)) + Data([10])) }
        for objective in objectives + (holdout ? ["balanced"] : []) {
            for noise in ["task", "launch"] {
                for stratum in ["null", "positive"] {
                    for index in 0..<n {
                        try emit(World(objective: objective, noise: noise, stratum: stratum, seed: UInt64((exploring ? 407_161_117 : holdout ? 307_161_117 : 203_161_117) + index * 2341)))
                    }
                }
            }
            for stratum in ["null", "positive", "protectedLoss", "toolLoss", "excessLoss", "floor", "lostID", "screenLoss", "slowdown", "drift", "closingControl", "missingFirst"] {
                try emit(World(objective: objective, noise: "deterministic", stratum: stratum, seed: exploring ? 419_001_731 : holdout ? 319_001_731 : 219_001_731))
            }
        }
    }
}
