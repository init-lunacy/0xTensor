import Foundation

/// Generate a reproducible pool before search. A round's membership depends
/// only on completed earlier rounds. Every profile faces the same items.
struct QuestionDesign {
    let seed: UInt64
    var controlled = false
    var pool: [Probe] {
        guard controlled else { return ordinary }
        return ordinary + verification
    }
    /// Distinct seed stream, fixed before any profile is measured.
    var verification: [Probe] {
        var seen = Set(ordinary.map(\.q))
        var rng = StudioRandom(state: seed ^ 0x4f1b_bcdc_47a9_38bd)
        let others = ProbeFamily.allCases.filter { $0 != .tools }.shuffled(using: &rng)
        let families = [ProbeFamily.tools] + Array(others.prefix(7))
        return families.map { family in
            var item = family.make(seed: rng.next(), stage: 0, level: 1)
            while !seen.insert(item.q).inserted {
                item = family.make(seed: rng.next(), stage: 0, level: 1)
            }
            return item
        }
    }
    private var ordinary: [Probe] {
        (0..<3).flatMap { round in
            (round == 0 ? ProbeFamily.initial : ProbeFamily.allCases).flatMap { family in
                (round == 0 ? [1] : [0, 1, 2]).map { family.make(seed: seed, stage: round, level: $0) }
            }
        }
    }
    /// Set once per cohort from the original pilots. A slow device gets a
    /// longer leash. A single runaway generation cannot extend its own limit.
    static func followUpSeconds(_ rows: [StudioRow]) -> Double {
        let times = rows.filter { $0.job.stage == .pilot }.flatMap(\.result.samples)
            .map(\.seconds).sorted()
        let floor = PilotDeadline.seconds
        guard !times.isEmpty else { return floor }
        let p90 = times[(9 * times.count - 1) / 10]
        return min(4 * floor, max(floor, ceil(4 * p90)))
    }

    var pilots: [String] { ProbeFamily.initial.map { id($0, 0, 1) } }
    private func id(_ family: ProbeFamily, _ round: Int, _ level: Int) -> String {
        "measure2-\(seed)-\(round)-\(family.rawValue)-\(level)"
    }

    func questions(for stage: Stage, in rows: [StudioRow], prior: [PilotObservation] = []) -> [String]? {
        if stage.full { return nil }
        if stage == .crossover { return verification.map(\.id) }
        if stage == .pilot { return pilots }
        let round = stage == .cut ? 1 : 2
        let earlier = rows.filter { $0.job.stage == .pilot || (round == 2 && $0.job.stage == .cut) }
        let repeats = RepeatEvidence(rows: earlier, prior: prior)
        let byID = Dictionary(grouping: earlier.flatMap(\.result.samples), by: \.prompt)
        // A single item cannot identify the difficulty of its entire family.
        // Shrink toward the cohort's pilot pass rate with a uniform Beta prior.
        let pilots = earlier.filter { $0.job.stage == .pilot }.flatMap(\.result.samples)
            .filter { $0.deadline != true && $0.outputLimit != true }
        let mean = Double(1 + pilots.filter(\.correct).count) / Double(2 + pilots.count)
        var ranked = [(family: ProbeFamily, priority: Double, level: Int, index: Int)]()
        for (index, family) in ProbeFamily.allCases.enumerated() {
            let original = byID[id(family, 0, 1)] ?? []
            let second = (0...2).compactMap { level in
                byID[id(family, 1, level)].map { (level, $0) }
            }.first
            let previous = second?.1 ?? original
            let clean = previous.filter { $0.deadline != true && $0.outputLimit != true }
            let n = Double(max(1, clean.count))
            let rate = Double(clean.filter(\.correct).count) / n
            // Variation within a repeated profile is weak evidence of a
            // difference between profiles. Never transfer it to a fresh item.
            let confidence = previous.first.map { repeats.confidence($0.prompt) } ?? 1
            let disagreement = 4 * rate * (1 - rate) * confidence
            let relativeCost = TrialResult.middle(previous.map(\.seconds))
            let coverage = previous.isEmpty ? 4.0 : (round == 2 && second == nil ? 2.0 : 0.0)
            // Diversity and information per unit cost. Reserve a tool check.
            let information = (0.25 + disagreement) / sqrt(max(0.25, relativeCost))
            let reliability = Double(clean.count) / Double(max(1, previous.count))
            let priority = coverage + information * reliability + (family == .tools ? 10 : 0)
            let last = second?.0 ?? 1
            let weight = confidence / 2
            let estimate = previous.isEmpty ? mean : rate * weight + mean * (1 - weight)
            let shift: Int
            if !previous.isEmpty && reliability < 0.75 {
                shift = -1
            } else if estimate > 0.75 && (previous.isEmpty || reliability == 1) {
                shift = 1
            } else if estimate < 0.25 {
                shift = -1
            } else {
                shift = 0
            }
            ranked.append((family, priority, min(2, max(0, last + shift)), index))
        }
        return ranked.sorted { a, b in
            a.priority == b.priority ? a.index < b.index : a.priority > b.priority
        }.prefix(stage.range.count).map { id($0.family, round, $0.level) }
    }
}

extension Campaign {
    func screeningLimit(_ stage: Stage) -> Double? {
        if stage == .pilot { return PilotDeadline.seconds }
        guard !stage.full, plan.options.observes else { return nil }
        return QuestionDesign.followUpSeconds(rows)
    }
}

extension CampaignPlan {
    var design: QuestionDesign? { options.observes ? options.bankDesign : nil }
    var pilotIDs: [String] { design?.pilots ?? Array(AdaptiveScreen.ids.prefix(8)) }
}
