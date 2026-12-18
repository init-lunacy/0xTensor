import Foundation

/// Version 2. Each refinement has one measured parent. Transfer one useful setting,
/// or perturb one coordinate if no measured improvement transfers to the leader.
enum FeedbackSearch {
    private enum Axis: String, CaseIterable {
        case route = "Computation policy"
        case runtime = "Metal"
        case cache = "KV precision"
        case selector = "Draft selector"
        case verification = "Draft verification"
        case gpu = "GPU share"
        case target = "Weight recipe"

        func transfer(_ source: Profile, onto destination: Profile) -> Profile {
            if self == .target, let a = source.discovery?.target, let b = destination.discovery?.target {
                let changed = [a.family != b.family, a.high != b.high, a.strength != b.strength]
                guard changed.filter({ $0 }).count == 1 else { return destination }
            }
            var p = destination
            var r = destination.discovery ?? DiscoveryRecipe()
            let other = source.discovery ?? DiscoveryRecipe()
            switch self {
            case .route: p.routing = source.routing
            case .runtime: p.runtime = source.runtime
            case .cache: p.compactKV = source.compactKV
            case .target: r.target = other.target
            case .selector: r.selector = other.selector
            case .verification: r.verifyAll = other.verifyAll
            case .gpu: r.gpu = other.gpu
            }
            p.discovery = r == DiscoveryRecipe() ? nil : r
            return p
        }
    }

    static func repair(_ rows: [TrialResult], excluding rejected: Set<Trial> = []) -> Proposal? {
        let seen = Set(rows.map(\.trial)).union(rejected)
        for row in rows where row.trial.profile.routing == .finite {
            let faults = row.samples.filter { !$0.correct && ($0.toolRetries ?? 0) > 0 }
            guard faults.count >= 2 else { continue }
            var p = row.trial.profile
            p.routing = .repair
            let trial = Trial(profile: p, effort: row.trial.effort)
            if !seen.contains(trial) {
                return Proposal(
                    trial: trial, parent: row.trial,
                    reason:
                        "Tool failures on \(faults.count) missed probes. Test only the restricted tool repair policy."
                )
            }
        }
        return nil
    }

    static func next(_ rows: [TrialResult], plan: Experiment) throws -> Proposal {
        let eligible = AdaptiveScreen.ordered(rows, plan: plan, size: AdaptiveScreen.firstCount)
        let ranked = eligible.filter { !$0.samples.contains { $0.deadline == true } }
        guard let leader = ranked.first else {
            throw AppFailure(
                "No pilot finished within the time and memory limits. Review the slowest probes.")
        }
        let seen = Set(rows.map(\.trial))
        if let repair = repair(ranked, excluding: seen) { return repair }
        let round = Round(leader: leader, ranked: ranked, seen: seen)
        if let transfer = round.transfer(plan: plan) { return transfer }
        let first = Discovery.seeds.count
        let attempts = rows.dropFirst(first)
        let priorMixes = Set(rows.prefix(first).compactMap { $0.trial.profile.discovery?.target })
        let triedWeights = attempts.contains { row in
            guard let mix = row.trial.profile.discovery?.target else { return false }
            return !priorMixes.contains(mix)
        }
        let triedDraft = attempts.contains {
            ![0, 50, -50].contains($0.trial.profile.discovery?.selector ?? 0)
        }
        if !triedWeights, let candidate = round.weights() { return candidate }
        if !triedDraft, let candidate = round.draft() { return candidate }
        if let candidate = round.weights() ?? round.draft() { return candidate }
        throw AppFailure("No distinct controlled refinement remains.")

    }

    private struct Round {
        let leader: TrialResult
        let ranked: [TrialResult]
        let seen: Set<Trial>
        func propose(_ p: Profile, from parent: TrialResult, _ reason: String) -> Proposal? {
            let t = Trial(profile: p, effort: parent.trial.effort)
            guard !seen.contains(t), p.discovery?.valid != false else { return nil }
            return Proposal(trial: t, parent: parent.trial, reason: reason)
        }

        func transfer(plan: Experiment) -> Proposal? {
            // A donor must beat an actual matched trial. A higher acceptance rate
            // or decode speed alone cannot compensate for lost hits or a longer wait.
            for donor in ranked {
                for comparison in ranked where comparison.id != donor.id {
                    let change = PilotChange(donor, comparison)
                    guard change.improved,
                        AutoSelection.utility(donor, plan) > AutoSelection.utility(comparison, plan)
                    else { continue }
                    for axis in Axis.allCases {
                        let source = donor.trial.profile
                        guard axis.transfer(source, onto: comparison.trial.profile) == source else {
                            continue
                        }
                        if let proposal = propose(
                            axis.transfer(source, onto: leader.trial.profile), from: leader,
                            "\(axis.rawValue) improved a matched pair (\(change.summary)). Test it alone on the leader."
                        ) {
                            return proposal
                        }
                    }
                }
            }

            return nil
        }

        func weights() -> Proposal? {
            guard let parent = ranked.first(where: { $0.trial.profile.discovery?.target != nil }),
                let mix = parent.trial.profile.discovery?.target
            else { return nil }
            let misses = parent.samples.filter { !$0.correct }.map { String($0.prompt.suffix(2)) }
                .joined(separator: ", ")
            let reason = misses.isEmpty ? "All probes passed." : "Missed \(misses)."
            let direction = misses.isEmpty ? -1 : 1
            let step = max(1, mix.family.size / 8)
            for delta in [1, -1, 2, -2] {
                var p = parent.trial.profile
                let high = mix.high + delta * direction * step
                p.discovery?.target = .init(high: high, strength: mix.strength, family: mix.family)
                if let proposal = propose(
                    p, from: parent,
                    "\(reason) Change only the 8-bit allocation from \(mix.high) to \(high).")
                {
                    return proposal
                }
                let strength = mix.strength - delta * direction * 10
                p.discovery?.target = .init(high: mix.high, strength: strength, family: mix.family)
                if let proposal = propose(
                    p, from: parent,
                    "\(reason) Change only LoRA strength from \(mix.strength)% to \(strength)%.")
                {
                    return proposal
                }
            }
            return nil
        }
        func draft() -> Proposal? {
            let center = leader.trial.profile.discovery?.selector ?? 0
            for step in [25, -25, 10, -10, 15, -15, 5, -5] {
                let amount = center + (center < 0 ? -step : step)
                var p = leader.trial.profile
                var recipe = p.discovery ?? DiscoveryRecipe()
                recipe.selector = amount
                p.discovery = recipe == DiscoveryRecipe() ? nil : recipe
                if let proposal = propose(
                    p, from: leader,
                    "Keep the leading weights and runtime. Test selector \(amount)% against \(center)%.")
                {
                    return proposal
                }
            }
            return nil
        }
    }
}

/// Per-question recovery and regression stay separate, even on equal totals.
struct PilotChange {
    let recovered: [String]
    let lost: [String]
    let timeRatio: Double
    let hitDelta: Int
    init(_ child: TrialResult, _ parent: TrialResult) {
        let before = Set(parent.samples.filter(\.correct).map(\.prompt))
        let after = Set(child.samples.filter(\.correct).map(\.prompt))
        recovered = after.subtracting(before).sorted()
        lost = before.subtracting(after).sorted()
        timeRatio = child.total / max(0.000001, parent.total)
        hitDelta = child.hits - parent.hits
    }
    var improved: Bool { (hitDelta > 0 && timeRatio <= 1) || (hitDelta == 0 && timeRatio <= 0.97) }
    var summary: String {
        String(
            format: "%d recovered, %d lost, %+.1f%% time", recovered.count, lost.count,
            (timeRatio - 1) * 100)
    }
}
