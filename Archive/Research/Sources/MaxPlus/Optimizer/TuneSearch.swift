import Foundation

/// Deterministic matched coverage. Indices belong to the frozen list, never to
/// the mixed-radix domain used by earlier optimizers.
struct TuneScreen: Codable, Sendable {
    let index: Int
    let score: Double?
    let reason: String
    var eligible: Bool { score != nil }
}

extension TuneIntent {
    enum Stop: String, Codable, Sendable {
        case covered = "All permitted settings screened"
        case budget = "Time budget reached"
        case reserved = "Limited screening to reserve confirmation time"
        case unstable = "Operating conditions changed"
        case incomplete = "Missing measurements"
        case drift = "Controls drifted"
        case unsafe = "Resource ceiling exceeded"
    }

    /// Never let a new proposal displace a confirmation already in progress.
    /// The estimated reserve is separate from the runner's actual deadline.
    private func fits(_ run: Campaign, blocks: Int, replies: Int) -> Bool {
        guard preferences.minutes > 0 else { return true }
        let available = Double(preferences.minutes * 60) - run.spentSeconds
        let setup = run.rows.map(\.setupSeconds).max() ?? 0
        let average = run.rows.map { $0.result.total / Double($0.job.stage.replyCount) }.max() ?? 0
        return available > setup * Double(blocks + 1) + average * Double(replies)
    }

    private func invalid(_ run: Campaign) -> Stop? {
        guard run.stableConditions, run.rows.allSatisfy({ row in
            ["nominal", "fair"].contains(row.thermal) && row.result.samples.allSatisfy {
                ["nominal","fair"].contains($0.thermal.lowercased())
            }
        }) else { return .unstable }
        guard run.rows.allSatisfy({ $0.result.peak <= Double(preferences.maximumGiB) }) else { return .unsafe }
        if preferences.minutes > 0 && run.spentSeconds >= Double(preferences.minutes * 60) { return .budget }
        return nil
    }

    /// Try isolated changes first. Order interactions by their measured parent
    /// gain per second. A weak parent still gets coverage when time permits.
    private func nextIndex(_ run: Campaign) -> Int {
        let rows = run.at(.pilot)
        guard let first = rows.first else { return 0 }
        let remaining = trials.indices.dropFirst().filter { index in !rows.contains { $0.job.index == index } }
        let singles = remaining.filter {
            trials[$0].profile.routing == baseline.profile.routing ||
                trials[$0].profile.deployment == baseline.profile.deployment
        }
        if let i = singles.first { return i }
        func value(_ i: Int) -> Double {
            guard let parent = rows.first(where: { $0.job.trial.profile.deployment == trials[i].profile.deployment && $0.job.trial.profile.routing == baseline.profile.routing }),
                  let gain = preferences.score(parent.result, against: first.result) else { return -.infinity }
            return gain / max(0.001, parent.cost)
        }
        return remaining.sorted {
            value($0) == value($1) ? $0 < $1 : value($0) > value($1)
        }.first ?? 0
    }

    private func choice(_ run: Campaign) -> (screens: [TuneScreen], selected: Int?, floor: Double, stop: Stop) {
        let rows = run.at(.pilot)
        func stop(_ cause: Stop) -> ([TuneScreen], Int?, Double, Stop) { ([], nil, preferences.floor, cause) }
        if let cause = invalid(run) { return stop(cause) }
        guard rows.count >= 3, rows.last?.job.index == 0, let first = rows.first?.result, let last = rows.last?.result else {
            return stop(.budget)
        }
        guard let drift = preferences.score(first, against: last),
              let inverse = preferences.score(last, against: first) else { return stop(.incomplete) }
        guard preferences.stable(first, last) else { return stop(.drift) }
        let floor = max(preferences.floor, abs(drift), abs(inverse))
        let screens = rows.dropFirst().dropLast().map { row -> TuneScreen in
            let candidate = row.result
            func reject(_ reason: String) -> TuneScreen {
                TuneScreen(index: row.job.index, score: nil, reason: reason)
            }
            guard candidate.hits > 0 else { return reject("No correct answers in this screen") }
            guard let a = preferences.score(candidate, against: first),
                  let b = preferences.score(candidate, against: last) else { return reject("Missing timing or timeout") }
            for base in [first, last] {
                if zip(candidate.samples, base.samples).contains(where: { !$0.correct && $1.correct })
                    || preferences.failureIncreased(candidate, base) {
                    return reject("Lost a screening answer or increased failures")
                }
                if candidate.total > base.total * (1 + Double(preferences.slowdown) / 100) {
                    return reject("Exceeded the completion limit")
                }
            }
            guard min(a,b) > floor else { return reject("Below the useful gain or measured drift") }
            return TuneScreen(index: row.job.index, score: min(a,b), reason: "Cleared both screens")
        }
        let best = screens.filter(\.eligible).sorted { a, b in
            if a.score != b.score { return (a.score ?? 0) > (b.score ?? 0) }
            let x = rows.first { $0.job.index == a.index }?.setupSeconds ?? .infinity
            let y = rows.first { $0.job.index == b.index }?.setupSeconds ?? .infinity
            return x == y ? a.index < b.index : x < y
        }.first
        let missing = rows.contains { !preferences.canMeasure($0.result) }
        let stop: Stop = rows.count == screenCount ? .covered : .reserved
        return (screens, best?.index, floor, missing && best == nil ? .incomplete : stop)
    }

    func next(in run: Campaign) -> JobSpec? {
        guard invalid(run) == nil else { return nil }
        let pilots = run.at(.pilot)
        if pilots.count < 2 || pilots.last?.job.index != 0 {
            guard fits(run, blocks: 1, replies: Stage.pilot.replyCount) else { return nil }
            let preserveFinal = pilots.count >= 2 && !fits(run, blocks: confirmations.count + 2,
                replies: Stage.pilot.replyCount * 2 + Stage.final.replyCount * confirmations.count)
            let index = preserveFinal ? 0 : nextIndex(run)
            return JobSpec(stage: .pilot, index: index, trial: trials[index])
        }
        let stages = confirmations
        let k = run.rows.count - pilots.count
        guard k < stages.count, let winner = choice(run).selected,
              fits(run, blocks: stages.count - k, replies: (stages.count - k) * Stage.final.replyCount) else { return nil }
        let index = stages[k] == .final ? winner : 0
        return JobSpec(stage: stages[k], index: index, trial: trials[index])
    }

    func report(_ run: Campaign) -> CampaignReport {
        let selection = choice(run)
        let result = TuneDecision.evaluate(run, chosen: selection.selected, floor: selection.floor,
                                           screens: selection.screens, stop: selection.stop)
        let winner = result.outcome == .improved ? run.at(.final).first?.job.trial : nil
        let measured = run.at(.pilot)
        let frontier = measured.filter { row in
            guard row.job.index != 0, selection.screens.contains(where: { $0.index == row.job.index && $0.eligible })
            else { return false }
            return !measured.contains { other in
                guard selection.screens.contains(where: { $0.index == other.job.index && $0.eligible }) else { return false }
                return preferences.dominates(other.result, row.result)
            }
        }.map { PilotObservation($0.job.index, $0.result) }
        return CampaignReport(frontier: frontier, coverage: Set(measured.map(\.job.index)).count,
            total: trials.count, checks: [], winner: winner, unstable: !run.stableConditions,
            summary: (winner == nil ? result.outcome.rawValue : "Measured gain") + " · " + result.reason, outstandingAxes: [],
            agentReview: result.outcome != .improved, methods: [preferences.label], persistentMisses: [],
            tuning: result)
    }
}

extension TunePreferences {
    func dominates(_ a: TrialResult, _ b: TrialResult) -> Bool {
        func values(_ result: TrialResult) -> [Double] {
            [result.total, ProfileProof.Goal.firstText.mean(result) ?? 0, -result.accuracy, result.peak]
        }
        guard canMeasure(a), canMeasure(b) else { return false }
        let x = values(a), y = values(b)
        let axes = weights.indices.filter { weights[$0] > 0 }
        return axes.allSatisfy { x[$0] <= y[$0] } && axes.contains { x[$0] < y[$0] }
    }
}
