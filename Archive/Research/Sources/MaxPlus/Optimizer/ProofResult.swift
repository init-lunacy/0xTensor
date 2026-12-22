import Foundation

/// Effects are conditional on this workload and session. A repeated order is part of
/// the same question, never another independent observation.
struct ProofResult: Codable, Sendable {
    enum Outcome: String, Codable, Sendable {
        case improved = "Verified improvement"
        case keep = "Keep current"
        case uncertain = "Inconclusive"
    }
    struct Effect: Codable, Sendable {
        let reference, candidate, lower, upper, completionCostUpper: Double
        let lost, gained: [String]
    }
    let outcome: Outcome
    let reason: String
    var effects: [Effect] = []
    var threshold: Double?

    static func compare(_ candidate: TrialResult, to control: TrialResult, goal: ProfileProof.Goal) -> Effect? {
        guard let before = goal.mean(control), let after = goal.mean(candidate) else { return nil }
        let pairs = Array(zip(candidate.samples, control.samples))
        let count = Corpus.combined.count
        guard pairs.count == 2 * count else { return nil }
        var lost = [String](), gained = [String]()
        var values = [(Double, Double, Double, Double)]()
        for (a,b) in pairs where a.correct != b.correct {
            let label = "\(a.prompt) · pass \(a.pass + 1)"
            if a.correct { gained.append(label) } else { lost.append(label) }
        }
        for i in 0..<count {
            let (a,b) = pairs[i]
            let (c,d) = pairs[ProbeOrder.secondPassOffset(for: i, count: count)]
            guard let x = goal.time(a), let y = goal.time(b), let z = goal.time(c), let w = goal.time(d)
            else { return nil }
            values.append((x+z, y+w, a.seconds+c.seconds, b.seconds+d.seconds))
        }
        var rng = StudioRandom(state: 314159)
        var gains = [Double](), costs = [Double]()
        for _ in 0..<1000 {
            var x = 0.0, y = 0.0, z = 0.0, w = 0.0
            for _ in values {
                let pair = values[rng.pick(count)]
                x += pair.0
                y += pair.1
                z += pair.2
                w += pair.3
            }
            gains.append(1 - x/y)
            costs.append(z/w - 1)
        }
        gains.sort()
        costs.sort()
        return Effect(reference: before, candidate: after, lower: gains[24], upper: gains[974],
                      completionCostUpper: costs[974], lost: lost, gained: gained)
    }
}

extension ProfileProof {
    private func evaluate(_ run: Campaign) -> ProofResult {
        guard run.finished, run.stableConditions else {
            return ProofResult(outcome: .uncertain, reason: "Incomplete run or changing power or temperature.")
        }
        if finalist(run) == nil, run.at(.pilot).count == candidates.count + 2 {
            let rows = run.at(.pilot)
            if let first = rows.first.flatMap({ goal.mean($0.result) }),
               let last = rows.last.flatMap({ goal.mean($0.result) }),
               max(first, last) <= min(first, last) * 1.15,
               rows.allSatisfy({ goal.mean($0.result) != nil && $0.result.samples.allSatisfy { $0.deadline != true } }) {
                return ProofResult(outcome: .keep, reason: "No candidate cleared the screen. Skipped 636 confirmation replies.")
            }
        }
        guard let selected = finalist(run), let row = run.at(.final).first?.result,
              let a = run.at(.opening).first?.result, let b = run.at(.closing).first?.result else {
            return ProofResult(outcome: .uncertain, reason: "No clear improvement above screening noise. Confirmation skipped.")
        }
        let controls = [a,b]
        let effects = controls.compactMap { ProofResult.compare(row, to: $0, goal: goal) }
        func result(_ outcome: ProofResult.Outcome, _ reason: String) -> ProofResult {
            ProofResult(outcome: outcome, reason: reason, effects: effects, threshold: selected.floor)
        }
        guard effects.count == 2,
              max(a.total,b.total) <= 1.15 * min(a.total,b.total),
              max(effects[0].reference, effects[1].reference) <= 1.15 * min(effects[0].reference, effects[1].reference)
        else { return result(.uncertain, "Missing content timing or excessive control drift.") }
        let goals = run.plan.goals
        guard row.peak <= Double(goals.maximumGiB), row.hits > 0,
              row.hits * 100 >= goals.minimumAccuracy * row.samples.count else {
            return result(.keep, "Accuracy or memory limit missed.")
        }
        func tail(_ x: TrialResult) -> Double {
            x.samples.map(\.seconds).sorted()[Int(0.95 * Double(x.samples.count - 1))]
        }
        func retries(_ x: TrialResult) -> Int {
            x.samples.reduce(0) { $0 + ($1.toolRetries ?? 0) }
        }
        for control in controls {
            // Strict paired non-loss also protects every tool and all 14 app cases on each pass.
            guard !zip(row.samples,control.samples).contains(where: { !$0.correct && $1.correct }) else {
                return result(.keep, "A previously correct answer was lost.")
            }
            guard retries(row) <= retries(control),
                  row.samples.count(where: { $0.emptyAnswer == true }) <= control.samples.count(where: { $0.emptyAnswer == true }),
                  row.samples.count(where: { $0.outputLimit == true }) <= control.samples.count(where: { $0.outputLimit == true })
            else { return result(.keep, "Tool retries, empty replies or truncated replies increased.") }
            guard tail(row) <= tail(control) * 1.05 else {
                return result(.keep, "The 95th-percentile reply time increased by more than 5%.")
            }
        }
        if effects.contains(where: { $0.upper <= selected.floor }) {
            return result(.keep, "The improvement fell short of the required margin.")
        }
        guard effects.allSatisfy({ $0.lower > selected.floor && $0.completionCostUpper <= 0 }) else {
            return result(.uncertain, "Timing bounds do not establish a useful gain without slowing completion.")
        }
        return result(.improved, "Both controls passed on this Mac for the tested workload.")
    }

    func report(_ run: Campaign) -> CampaignReport {
        let result = evaluate(run)
        return CampaignReport(
            frontier: [], coverage: Set(run.rows.map(\.result.trial)).count, total: candidates.count + 1,
            checks: [], winner: result.outcome == .improved ? finalist(run)?.trial : nil,
            unstable: !run.stableConditions, summary: result.outcome.rawValue + " · " + result.reason,
            outstandingAxes: [], agentReview: false, methods: [goal.rawValue], persistentMisses: [],
            proofResult: result)
    }
}
