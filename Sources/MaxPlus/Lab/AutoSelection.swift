import Foundation

enum AutoDepth: String, CaseIterable, Codable, Sendable {
    case focused, wide, exhaustive, discovery
    var label: String {
        switch self {
        case .focused: "Focused"
        case .wide: "Wide"
        case .exhaustive: "Full grid"
        case .discovery: "Discover"
        }
    }
}

struct AutoOptions: Codable, Sendable, Equatable {
    var depth: AutoDepth = .focused
    var finalists = 2
    var buildNew = false
    var repeatFinal = false
    var recheck: Bool? = true
    var customFloor = false
    var protectRegression: Bool? = false
    var includeGreedy = true

    var adaptive: Bool?

    var searchVersion: Int?
    var iterations: Int?
    var steps: Int { depth == .discovery ? (iterations ?? 3) : 0 }
    var protected: Self {
        guard depth == .discovery else { return self }
        var copy = self
        copy.searchVersion = searchVersion ?? 2
        copy.adaptive = true
        copy.buildNew = true
        copy.repeatFinal = true
        copy.recheck = true
        copy.protectRegression = true
        copy.includeGreedy = false
        copy.iterations = min(6, max(1, steps))
        return copy
    }
    func requestCount(_ seedCount: Int) -> Int {
        let count = seedCount + min(6, max(0, steps))
        let extra = adaptive == true ? AdaptiveScreen.capacity(count) * AdaptiveScreen.extraCount : 0
        return extra + count * 8 + ((recheck == true ? 2 : 1) + min(count, finalists)) * 106
            * (repeatFinal ? 2 : 1)
    }
    func candidates(available: Set<Weights>) -> [Trial] {
        if depth == .discovery { return Discovery.starting(searchVersion ?? 2).map(\.trial) }
        var rows = [Trial]()
        func add(
            _ weights: Weights, _ route: Routing, _ runtime: RuntimeChoice = .tuned,
            _ compact: Bool = false, _ effort: Effort = .auto
        ) {
            guard available.contains(weights) || (weights.custom && buildNew) else { return }
            let profile = Profile(weights: weights, runtime: runtime, compactKV: compact, routing: route)
            let trial = Trial(profile: profile, effort: effort)
            if !rows.contains(trial) { rows.append(trial) }
        }
        add(.focus, .apex)
        add(.apex32, .apex)
        if includeGreedy { add(.focus, .greedy) }
        if depth == .wide {
            add(.apex32, .standard)
            add(.focus, .apex, .stock)
            add(.focus, .apex, .tuned, true)
            add(.focus, .standard, .tuned, false, .low)
            add(.m4, .apex)
            add(.imprint, .apex)
            for weight in Weights.allCases where weight.custom { add(weight, .apex) }
        }
        if depth == .exhaustive {
            for w in Weights.allCases {
                for r in RuntimeChoice.allCases {
                    for kv in [false, true] { add(w, .apex, r, kv) }
                }
            }
        }
        return rows
    }
}

/// Pilot scores only nominate finalists. They never contribute to the final hit count.
struct AutoEvidence: Codable, Sendable {
    let options: AutoOptions
    let pilotSHA256: String
    var pilots: [TrialResult]
    let reusedBaseline: Date?
    var closingControl: TrialResult?
    var controlSource: Date?
    var followup: [TrialResult]?
    var screeningSource: Date?
    var inventory: [Trial]?

    func validate(shortlist: [Trial], plan: Experiment, finalIDs: Set<String>) throws {
        let invalid = AppFailure("Pilot records and automatic finalists disagree.")
        guard (options.recheck == true) == (closingControl != nil),
            closingControl == nil || closingControl?.trial == AutoSelection.baseline,
            plan.corpus == .combined, plan.shortlist == shortlist,
            shortlist.first == AutoSelection.baseline,
            plan.repetitions == (options.repeatFinal ? 2 : 1),
            (1...3).contains(options.finalists), (1...40).contains(pilots.count),
            pilotSHA256.count == 64, pilotSHA256.allSatisfy(\.isHexDigit),
            Set(pilots.map(\.id)).count == pilots.count,
            let first = pilots.first
        else { throw invalid }
        let ids = Set(first.samples.map(\.prompt))
        let possible: Set<Trial>
        if options.depth == .discovery {
            try Discovery.verify(self, plan: plan, complete: true)
            possible = Set(pilots.map(\.trial))
        } else {
            possible = Set(options.candidates(available: Set(Weights.allCases)))
        }
        guard ids.count == 8, ids.isDisjoint(with: finalIDs) else { throw invalid }
        for row in pilots {
            guard possible.contains(row.trial), row.samples.count == 8,
                options.depth == .discovery || !row.samples.contains(where: { $0.deadline == true }),
                row.samples.map(\.prompt) == first.samples.map(\.prompt),
                row.samples.allSatisfy({
                    ($0.emptyAnswer != true || !$0.correct) && $0.pass == 0 && $0.seconds > 0
                        && $0.firstText > 0 && $0.peakGiB > 0
                        && !$0.prompt.isEmpty && $0.prompt.utf8.count <= 100
                        && ($0.decodeRate.map { $0 > 0 } ?? true)
                })
            else { throw invalid }
        }
        guard options.adaptive == true || followup == nil else { throw invalid }
        let selected =
            options.adaptive == true
            ? try validateRounds(plan: plan, finalIDs: finalIDs)
            : AutoSelection.finalists(pilots, goals: plan, limit: options.finalists)
        guard !selected.isEmpty, shortlist == [AutoSelection.baseline] + selected else { throw invalid }
    }
}

enum AutoSelection {
    static let baseline = Trial(profile: Profile(), effort: .auto)
    static func finalists(_ rows: [TrialResult], goals: Experiment, limit: Int) -> [Trial] {
        let valid = rows.filter {
            $0.samples.count == 8 && $0.peak > 0 && $0.peak <= Double(goals.maximumGiB)
        }
        // Accuracy leads on the small set. Favor the best whole-workload time at equal accuracy.
        let sorted = valid.sorted { lhs, rhs in
            if lhs.hits != rhs.hits { return lhs.hits > rhs.hits }
            let a = utility(lhs, goals)
            let b = utility(rhs, goals)
            if a != b { return a > b }
            return lhs.id < rhs.id
        }
        return sorted.prefix(limit).map(\.trial)
    }
    static func utility(_ row: TrialResult, _ plan: Experiment) -> Double {
        let mean = row.total / Double(max(1, row.samples.count))
        let rate = TrialResult.middle(row.speeds)
        return Double(plan.quality) * row.accuracy + Double(plan.latency) / (1 + mean / 2)
            + Double(plan.firstText) / (1 + row.first) + Double(plan.memory) / (1 + row.peak / 16)
            + Double(plan.throughput ?? 0) * rate / (50 + rate)
    }
    static func points(_ row: TrialResult, plan: Experiment) -> Double? {
        guard row.score(plan) != nil else { return nil }
        let scale = Double(
            plan.quality + plan.latency + plan.firstText + plan.memory + (plan.throughput ?? 0))
        return 100 * utility(row, plan) / scale
    }
    static func winner(
        _ results: [TrialResult], plan: Experiment, protectRegression: Bool = false,
        closingControl: TrialResult? = nil
    )
        -> TrialResult?
    {
        guard let reference = results.first, reference.trial == baseline, reference.total > 0 else {
            return nil
        }
        let controls = [reference] + (closingControl.map { [$0] } ?? [])
        let eligible = results.dropFirst().filter { row in
            controls.allSatisfy { reference in
                if protectRegression {
                    for pass in 0..<plan.repetitions {
                        let control = reference.samples.filter {
                            $0.pass == pass && $0.prompt.hasPrefix("app-")
                        }
                        let challenger = row.samples.filter {
                            $0.pass == pass && $0.prompt.hasPrefix("app-")
                        }
                        guard control.count == 14, challenger.count == 14,
                            challenger.filter(\.correct).count >= control.filter(\.correct).count
                        else { return false }
                    }
                }
                guard row.score(plan) != nil, row.hits >= reference.hits,
                    row.total <= reference.total, utility(row, plan) > utility(reference, plan)
                else { return false }
                return row.hits > reference.hits || row.total <= 0.97 * reference.total
            }
        }
        let best = eligible.sorted { a, b in
            let av = utility(a, plan)
            let bv = utility(b, plan)
            if av != bv { return av > bv }
            if a.hits != b.hits { return a.hits > b.hits }
            return a.id < b.id
        }.first
        return best ?? (controls.allSatisfy { $0.score(plan) != nil } ? reference : nil)
    }
}
