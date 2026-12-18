import Foundation

enum ComparisonMode: String, Codable, CaseIterable, Sendable {
    case automatic = "Automatic"
    case always = "Always"
    case off = "Off"
}

struct ControlledResult: Codable, Sendable {
    let reference, challenger: Int
    let settings: [String]
    let changes: [String]
    let screen: PairedEstimate?
    let estimate: PairedEstimate?
    let order: [Int]
    let cost: Double
    let decision: String
    let replace: Bool
}

/// The weakest retained member faces the next alternate. Labels and order
/// are frozen from pilots and the first elimination, before fresh evidence.
/// A comparison to the starting profile is diagnostic only.
struct Crossover {
    let reference, challenger: Int
    let settings: [String]
    let changes: [String]
    let screen: PairedEstimate?
    let order: [Int]
    let reason: String?
    let competitive: Bool

    init?(run: Campaign, domain: Domain, retained: [Int]) {
        let o = run.plan.options
        guard o.comparisons != .off, let marginal = retained.last else { return nil }
        let ranked = Racing(run: run).shortlist(.cut, limit: run.at(.cut).count)
        let alternate = ranked.first { !retained.contains($0) }
        let a = alternate == nil ? 0 : marginal
        let b = alternate ?? retained[0]
        reference = a
        challenger = b
        competitive = alternate != nil
        let space = domain.space
        var labels = domain.changes(a, b).map(\.rawValue)
        if space.segment(a).backend != space.segment(b).backend { labels.insert("Engine", at: 0) }
        settings = labels
        let before = space.features(a)
        let after = space.features(b)
        var details = [String]()
        if space.segment(a).backend != space.segment(b).backend {
            details.append("\(space.segment(a).backend.label) → \(space.segment(b).backend.label)")
        }
        for (i, axis) in StudioAxis.allCases.enumerated() where before[i + 1] != after[i + 1] {
            let choices = o.choices(axis)
            func name(_ n: Int) -> String { choices.indices.contains(n) ? choices[n] : "Unavailable" }
            details.append("\(axis.rawValue) · \(name(before[i+1])) → \(name(after[i+1]))")
        }
        changes = details
        let history = run.rows.filter { $0.job.stage == .pilot || $0.job.stage == .cut }
        func observed(_ id: Int) -> TrialResult? {
            let rows = history.filter {
                $0.job.index == id && (alternate != nil || $0.job.stage == .pilot)
            }
            guard let first = rows.first else { return nil }
            return TrialResult(trial: first.job.trial, samples: rows.flatMap(\.result.samples))
        }
        guard let x = observed(a), let y = observed(b) else { return nil }
        let paired = PairedEstimate(orders: [(x, y)], goals: run.plan.goals)
        screen = paired
        var rng = StudioRandom(state: o.seed ^ 0xef5c_1adb_87d5_0345)
        order = rng.pick(2) == 0 ? [a, b, b, a] : [b, a, a, b]
        let spent = history.reduce(0.0) { $0 + $1.cost }
        let mean = (x.total + y.total) / Double(x.samples.count + y.samples.count)
        let restart = x.trial.profile.resident != y.trial.profile.resident
        let setup = history.compactMap(\.execution)
        let activation = setup.filter { !$0.reused }.map(\.activation).max() ?? 0
        let projected =
            32 * mean + (restart ? 3 : 1) * activation + 4 * TrialResult.middle(setup.map(\.warmup))
        let minutes = o.tuning?.minutes ?? 0
        if !Self.stable(history, run.plan.device) {
            reason = "Power or temperature changed during screening."
        } else if minutes > 0 && spent + projected > Double(minutes) * 60 {
            reason = "The comparison would exceed the search time budget."
        } else if o.comparisons == .always {
            reason = nil
        } else if alternate == nil {
            reason = "No alternate is competing for a slot."
        } else if let paired {
            let band = paired.utility
            if band.upper < 0 && paired.gains == 0 {
                reason = "The alternate trails across questions."
            } else if band.lower == 0 && band.upper == 0 && paired.gains + paired.losses == 0
                && paired.aggregateDeltas == [0]
            {
                reason = "The screens gave identical scores."
            } else if projected > spent / 2 {
                reason = "The comparison would cost over half the screening time."
            } else {
                reason = nil
            }
        } else {
            reason = "Incomplete paired screening evidence."
        }
    }

    private static func stable(_ rows: [StudioRow], _ device: DeviceStamp) -> Bool {
        rows.allSatisfy { row in
            row.power == device.power && row.lowPower == device.lowPower
                && ([row.thermal] + row.result.samples.map(\.thermal)).allSatisfy {
                    ["nominal", "fair"].contains($0.lowercased())
                }
        }
    }

    func result(_ run: Campaign) -> ControlledResult {
        let rows = run.at(.crossover)
        func report(_ note: String, _ estimate: PairedEstimate? = nil, replace: Bool = false)
            -> ControlledResult
        {
            ControlledResult(
                reference: reference, challenger: challenger, settings: settings, changes: changes,
                screen: screen, estimate: estimate, order: rows.map(\.job.index),
                cost: rows.reduce(0.0) { $0 + $1.cost }, decision: note, replace: replace)
        }
        if let reason { return report(reason) }
        guard rows.map(\.job.index) == order else { return report("Comparison incomplete.") }
        guard Self.stable(rows, run.plan.device) else {
            return report("Excluded after a power or thermal change.")
        }
        let a = rows.filter { $0.job.index == reference }.map(\.result)
        let b = rows.filter { $0.job.index == challenger }.map(\.result)
        let orders = Array(zip(a, b))
        guard let estimate = PairedEstimate(orders: orders, goals: run.plan.goals) else {
            return report("Incomplete, capped or over-budget measurements. Original shortlist kept.")
        }
        if settings == [StudioAxis.allowance.rawValue] {
            let engaged = orders.allSatisfy { x, y in
                zip(x.samples, y.samples).contains { l, r in
                    guard let p = l.trace, let q = r.trace, (p.appliedBudgets ?? 0) > 0,
                        (q.appliedBudgets ?? 0) > 0, let m = p.forwardedTokens, let n = q.forwardedTokens
                    else { return false }
                    return m != n && p.limit != q.limit
                }
            }
            if !engaged { return report("No verified allowance change in both orders.", estimate) }
        }
        guard competitive else {
            return report("Starting profile comparison only. No slot changed.", estimate)
        }
        guard screen != nil, estimate.consistentGain else {
            return report("Evidence did not justify a slot change.", estimate)
        }
        return report("The alternate advances to the next independent screen.", estimate, replace: true)
    }
}

extension Orchestrator {
    var comparison: Crossover? {
        guard domain.options.comparisons != .off else { return nil }
        let count = run.at(.cut).count
        let kept = Racing(run: run).shortlist(.cut, limit: domain.options.cohortSize(count))
        return Crossover(run: run, domain: domain, retained: kept)
    }
}
