import Foundation

enum Bottleneck: String, Codable, Sendable {
    case tool = "Tool failures"
    case output = "Generation length"
    case memory = "Memory pressure"
    case startup = "Model switching"
    case response = "Response time"
    case correctness = "Incorrect answers"
}

struct Assessment: Codable, Sendable {
    let bottleneck: Bottleneck
    let wait, retryWait, tail: Double
    let failedCalls, misses, limitHits: Int
    let checks: [Finding]
    struct Finding: Codable, Sendable {
        enum Outcome: String, Codable, Sendable {
            case confirmed, regression, uncertain, inactive, limited
        }
        let test: String
        let outcome: Outcome
        let evidence: String
    }
}

/// The registry is deliberately stateless. Evaluators see completed measurements only.
protocol Evaluator: Sendable {
    func evaluate(_ row: StudioRow, against base: StudioRow?, goals: Experiment) -> Assessment.Finding?
}
struct ToolHealth: Evaluator {
    func evaluate(_ row: StudioRow, against base: StudioRow?, goals: Experiment) -> Assessment.Finding? {
        let a = row.result.samples
        let calls = a.reduce(0) { $0 + ($1.trace?.calls ?? 0) }
        let failed = a.reduce(0) { $0 + ($1.toolRetries ?? 0) }
        guard calls + failed > 0 || [.repair, .finite].contains(row.job.trial.profile.routing) else {
            return nil
        }
        let used = a.contains { $0.trace?.guided == true }
        let inactive = [.repair, .finite].contains(row.job.trial.profile.routing) && !used
        return .init(
            test: "Tool use", outcome: inactive ? .inactive : (failed > 0 ? .regression : .confirmed),
            evidence: "\(calls) calls · \(failed) failed" + (inactive ? " · Guidance never engaged" : "")
        )
    }
}
struct ResourcesCheck: Evaluator {
    func evaluate(_ row: StudioRow, against base: StudioRow?, goals: Experiment) -> Assessment.Finding? {
        let excess = row.result.peak > Double(goals.maximumGiB)
        let missing = (goals.throughput ?? 0) > 0 && row.result.speeds.isEmpty
        return .init(
            test: "Resource limits", outcome: excess ? .regression : (missing ? .uncertain : .confirmed),
            evidence:
                "\(Int(min(100000,row.result.peak*1024))) MiB peak · \(row.result.speeds.count) rate samples"
        )
    }
}
struct PairedPilot: Evaluator {
    func evaluate(_ row: StudioRow, against base: StudioRow?, goals: Experiment) -> Assessment.Finding? {
        guard let base, base.job.index != row.job.index,
            base.result.samples.map(\.prompt) == row.result.samples.map(\.prompt)
        else { return nil }
        if row.job.screen != nil,
            let pair = MatchedSample(row.result, against: base.result, goals: goals)
        {
            return .init(
                test: "Paired questions", outcome: pair.losses > pair.gains ? .regression : .uncertain,
                evidence:
                    "\(pair.gains) gained · \(pair.losses) lost · \(pair.wins) faster · \(Int((min(100,pair.ratio)*100).rounded()))% of reference time (robust) · paired SE \(String(format: "%.3f",sqrt(pair.noise)))"
            )
        }
        let delta = row.result.hits - base.result.hits
        let pairs = zip(row.result.samples, base.result.samples)
        let wins = pairs.filter { $0.seconds < $1.seconds }.count
        return .init(
            test: "Paired pilot", outcome: delta < 0 ? .regression : .uncertain,
            evidence: "\(delta) change in hits · faster on \(wins) of \(row.result.samples.count)")
    }
}
struct BudgetCheck: Evaluator {
    func evaluate(_ row: StudioRow, against base: StudioRow?, goals: Experiment) -> Assessment.Finding? {
        let hits = row.result.samples.filter { $0.deadline == true || $0.outputLimit == true }.count
        guard hits > 0 || row.job.trial.profile.deployment?.concise == true else { return nil }
        let engaged = row.result.samples.filter { $0.trace?.limit == 1536 }.count
        return .init(
            test: "Generation budget",
            outcome: hits > 0 ? .limited : (engaged > 0 ? .confirmed : .inactive),
            evidence: "\(hits) limits reached · \(engaged) short budgets")
    }
}

enum EvidenceChecks {
    static let evaluators: [any Evaluator] = [
        ResourcesCheck(), ToolHealth(), BudgetCheck(), PairedPilot(),
    ]
    static func verify(_ trace: RequestTrace?, for trial: Trial) throws {
        guard let trace, trace.valid, trace.policy == trial.profile.routing.rawValue,
            (trace.allowance ?? 100) == (trial.profile.deployment?.allowance ?? 100),
            trace.concise == (trial.profile.deployment?.concise == true),
            trial.effort == .auto || trial.effort.rawValue == trace.effort
        else {
            throw AppFailure("The service did not confirm the requested policy. No result was accepted.")
        }
    }
    static func validate(_ row: StudioRow) throws {
        guard let timing = row.execution, timing.valid, (0...86400).contains(row.setupSeconds),
            timing.build + timing.activation + timing.warmup <= row.setupSeconds + 0.1,
            row.result.samples.allSatisfy({
                ($0.toolRetries ?? 0) >= 0 && ($0.toolRetries ?? 0) <= 5 && $0.peakGiB < 10000
                    && $0.seconds < 86400 && $0.firstText <= $0.seconds + 0.1
                    && ($0.decodeRate ?? 0) < 1e8
            })
        else { throw AppFailure("Invalid execution measurements.") }
        if row.job.trial.profile.deployment != nil {
            for s in row.result.samples where s.deadline != true {
                try verify(s.trace, for: row.job.trial)
                guard let trace = s.trace, trace.engineSeconds + trace.toolSeconds <= s.seconds + 0.1,
                    [trace.firstDelta, trace.firstVisible, trace.firstReasoning, trace.longestGap]
                        .compactMap({ $0 }).allSatisfy({ $0 <= s.seconds + 0.1 }),
                    trace.calls >= (s.toolRetries ?? 0)
                else { throw AppFailure("Inconsistent request timing or tool counters.") }
            }
        }
    }
    static func assess(_ row: StudioRow, base: StudioRow?, goals: Experiment) -> Assessment {
        let r = row.result
        let failed = r.samples.filter { ($0.toolRetries ?? 0) > 0 }
        let retry = failed.reduce(0) { $0 + $1.seconds }
        let limit = r.samples.filter { $0.outputLimit == true || $0.deadline == true }.count
        let tail = r.samples.map(\.seconds).max() ?? 0
        let kind: Bottleneck
        if r.peak > Double(goals.maximumGiB) * 0.95 {
            kind = .memory
        } else if retry > 0.20 * r.total {
            kind = .tool
        } else if limit > 0 || tail > 0.45 * r.total {
            kind = .output
        } else if r.accuracy < 0.75 {
            kind = .correctness
        } else if row.setupSeconds > r.total * 0.7 {
            kind = .startup
        } else {
            kind = .response
        }
        return .init(
            bottleneck: kind, wait: r.total, retryWait: retry, tail: tail,
            failedCalls: failed.reduce(0) { $0 + ($1.toolRetries ?? 0) },
            misses: r.samples.count - r.hits, limitHits: limit,
            checks: evaluators.compactMap { $0.evaluate(row, against: base, goals: goals) })
    }
}

extension StudioRow {
    var cost: Double { result.total + setupSeconds }
    func observation(goals: Experiment, base: StudioRow?) -> PilotObservation {
        var p = PilotObservation(job.index, result)
        p.learnedBy = job.proposal?.proposal?.strategy
        p.cost = cost
        p.failures = result.samples.reduce(0) { $0 + ($1.toolRetries ?? 0) }
        if let base {
            let origin = PilotObservation(base.job.index, base.result)
            p.benefit =
                p.eligible(goals) && p.hits >= origin.hits
                ? max(0, p.preference(goals) - max(0, origin.preference(goals))) : 0
        }
        return p
    }
}
