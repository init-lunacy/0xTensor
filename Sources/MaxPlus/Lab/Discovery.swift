import Foundation

/// A strategy sees completed first-round measurements only. The scheduler owns
/// deduplication, budgets, replay and eligibility. Final questions never enter here.
private protocol DiscoveryStrategy: SendableMetatype {
    static var seeds: [Proposal] { get }
    static func proposals(_ history: SearchHistory) -> [Proposal]
}

struct Proposal: Sendable {
    let trial: Trial
    let reason: String
    let parent: Trial?
    init(trial: Trial, parent: Trial, reason: String) {
        self.trial = trial
        self.parent = parent
        self.reason = reason
    }
    init(
        _ reason: String, _ recipe: DiscoveryRecipe = .init(),
        runtime: RuntimeChoice = .tuned, compact: Bool = false
    ) {
        parent = nil
        var profile = Profile(runtime: runtime, compactKV: compact, routing: .apex)
        if recipe != DiscoveryRecipe() { profile.discovery = recipe }
        trial = Trial(profile: profile, effort: .auto)
        self.reason = reason
    }
}

private struct SearchHistory {
    let ranked: [TrialResult]
    var best: TrialResult { ranked[0] }
    var mixed: TrialResult? { ranked.first { $0.trial.profile.discovery?.target != nil } }
    var hardware: Profile {
        ranked.first { ($0.trial.profile.discovery?.needsBuild ?? false) == false }?.trial.profile
            ?? best.trial.profile
    }
    var draft: TrialResult {
        let rows = ranked.filter {
            let p = $0.trial.profile
            return p.discovery?.target == nil && p.runtime == .tuned && !p.compactKV
                && p.discovery?.verifyAll != true && (p.discovery?.gpu ?? 100) == 100
        }
        // If quality and time are effectively tied, prefer the more efficient draft.
        guard let leader = rows.first else { return best }
        return rows.filter { $0.hits == leader.hits && $0.total <= 1.02 * leader.total }
            .reduce(leader) { a, b in (b.acceptance ?? -1) > (a.acceptance ?? -1) ? b : a }
    }
    func combine(_ target: ProjectionMix?, selector: Int, reason: String) -> Proposal {
        let p = hardware
        var recipe = p.discovery ?? DiscoveryRecipe()
        recipe.target = target
        recipe.selector = selector
        return Proposal(reason, recipe, runtime: p.runtime, compact: p.compactKV)
    }
}

private enum WeightSearch: DiscoveryStrategy {
    static let seeds = [
        Proposal(
            "Split precision by measured projection error.",
            .init(target: .init(high: 22, strength: 85, family: .all))),
        Proposal(
            "Apply the adapter only to attention.",
            .init(target: .init(high: 11, strength: 85, family: .attention))),
        Proposal(
            "Apply the adapter only to shared experts.",
            .init(target: .init(high: 11, strength: 85, family: .expert))),
    ]
    static func proposals(_ history: SearchHistory) -> [Proposal] {
        guard let parent = history.mixed, let mix = parent.trial.profile.discovery?.target else {
            return []
        }
        let misses = parent.samples.filter { !$0.correct }.map(\.prompt)
        let recovered = history.ranked.first { other in
            other.trial.profile.discovery?.target?.family != mix.family
                && other.trial.profile.discovery?.target != nil
                && other.samples.contains { $0.correct && misses.contains($0.prompt) }
        }
        let alternate = recovered?.trial.profile.discovery?.target?.family
        let family = alternate == nil ? mix.family : .all
        let start = mix.high * family.size / mix.family.size
        let direction = misses.isEmpty ? -1 : 1
        let rationale =
            misses.isEmpty
            ? "All eight passed. Try fewer 8-bit edits."
            : "Missed \(misses.map { String($0.suffix(2)) }.joined(separator:", ")). Increase precision"
                + (alternate == nil ? "." : " and combine complementary families.")
        // Move toward the unedited checkpoint on failures, explore both directions on a plateau.
        return [10, -10, 20, -20, 5, -5, 15, -15].map { step in
            let high = min(family.size - 1, max(1, start + direction * max(1, family.size / 8)))
            let strength = min(125, max(25, mix.strength - step * direction))
            let target = ProjectionMix(high: high, strength: strength, family: family)
            return history.combine(
                target, selector: history.draft.trial.profile.discovery?.selector ?? 0,
                reason: "From \(mix.label). \(rationale)")
        }
    }
}

private enum DraftSearch: DiscoveryStrategy {
    static let seeds = [
        Proposal("Measure the fitted selector at half strength.", .init(selector: 50)),
        Proposal("Test the opposite selector adjustment.", .init(selector: -50)),
    ]
    static func proposals(_ history: SearchHistory) -> [Proposal] {
        let center = history.draft.trial.profile.discovery?.selector ?? 0
        return [25, -25, 50, -50, 10, -10, 15, -15].map { offset in
            let amount = min(100, max(-100, center + (center < 0 ? -offset : offset)))
            return history.combine(
                history.mixed?.trial.profile.discovery?.target, selector: amount,
                reason: "Refine the \(center)% selector using pilot quality, time and draft acceptance.")
        }
    }
}

private enum HardwareSearch: DiscoveryStrategy {
    static let seeds = [
        Proposal("Measure full draft verification.", .init(verifyAll: true)),
        Proposal("Test lower GPU duty on this Mac.", .init(gpu: 90)),
        Proposal("Measure the stock Metal kernels.", runtime: .stock),
        Proposal("Measure compressed cache storage.", compact: true),
    ]
    static func proposals(_ history: SearchHistory) -> [Proposal] {
        let winner = history.hardware
        var proposals = [Proposal]()
        for compact in [winner.compactKV, !winner.compactKV] {
            for runtime in [winner.runtime, winner.runtime == .tuned ? RuntimeChoice.stock : .tuned] {
                for verify in [false, true] {
                    var recipe = history.best.trial.profile.discovery ?? DiscoveryRecipe()
                    recipe.verifyAll = verify
                    recipe.gpu = winner.discovery?.gpu ?? 100
                    recipe.selector = history.draft.trial.profile.discovery?.selector ?? 0
                    proposals.append(
                        Proposal(
                            "Cross the leading profile with measured cache and kernel choices.",
                            recipe, runtime: runtime, compact: compact))
                }
            }
        }
        return proposals
    }
}

enum Discovery {
    private static let strategies: [any DiscoveryStrategy.Type] = [
        WeightSearch.self, DraftSearch.self, HardwareSearch.self,
    ]
    private static let originalSeeds =
        [Proposal("Apex reference with the original Focus weights.")] + strategies.flatMap { $0.seeds }
    static let seeds =
        originalSeeds + [
            Proposal(
                trial: Trial(profile: Profile(routing: .finite), effort: .auto),
                parent: originalSeeds[0].trial,
                reason: "Isolate restricted computation on the same weights.")
        ]
    static func starting(_ version: Int) -> [Proposal] { version == 1 ? originalSeeds : seeds }
    static func next(_ pilots: [TrialResult], plan: Experiment, version: Int = 2) throws -> Proposal {
        guard (1...2).contains(version) else { throw AppFailure("Unknown discovery policy.") }
        let initial = starting(version)
        if pilots.count < initial.count { return initial[pilots.count] }
        guard pilots.count < initial.count + 6 else { throw AppFailure("Refinement budget exhausted.") }
        if version == 2 { return try FeedbackSearch.next(pilots, plan: plan) }
        return try refine(pilots, iteration: pilots.count - initial.count, plan: plan)
    }
    // Preserve the original policy exclusively for replay and resume of v1 runs.
    private static func refine(_ pilots: [TrialResult], iteration: Int, plan: Experiment) throws
        -> Proposal
    {
        guard (0..<6).contains(iteration) else { throw AppFailure("Refinement budget exhausted.") }
        let ranked = AdaptiveScreen.ordered(pilots, plan: plan, size: AdaptiveScreen.firstCount)
        guard !ranked.isEmpty else { throw AppFailure("No pilot fit the memory budget.") }
        let history = SearchHistory(ranked: ranked)
        let seen = Set(pilots.map(\.trial))
        for offset in strategies.indices {
            let strategy = strategies[(iteration + offset) % strategies.count]
            if let new = strategy.proposals(history).first(where: { !seen.contains($0.trial) }) {
                return new
            }
        }
        throw AppFailure("No distinct candidate remains within these bounds.")
    }

    /// Rebuild the exact sequence from the recorded prefix before trusting a resume or replay.
    static func verify(_ evidence: AutoEvidence, plan: Experiment, complete: Bool) throws {
        let invalid = AppFailure("Discovery evidence or its protections changed. Start a new search.")
        let options = evidence.options
        let rows = evidence.pilots
        let version = options.searchVersion ?? 0
        let seeds = starting(version)
        guard (1...2).contains(version), options.depth == .discovery, options.protected == options,
            (1...6).contains(options.steps),
            plan.maximumGiB <= 22, plan.repetitions == 2, evidence.reusedBaseline == nil,
            evidence.controlSource == nil,
            rows.count <= seeds.count + options.steps,
            !complete || rows.count == seeds.count + options.steps,
            evidence.inventory == inventory(rows, version: version)
        else { throw invalid }
        var prefix = [TrialResult]()
        for row in rows {
            guard row.samples.map(\.prompt) == Array(AdaptiveScreen.ids.prefix(8)),
                row.samples.allSatisfy({
                    $0.validAcceptance && (0...5).contains($0.toolRetries ?? 0)
                        && ($0.completionTokens ?? 0) >= 0 && ($0.outputLimit != true || !$0.correct)
                        && ($0.deadline != true
                            || (version == 2 && !$0.correct && $0.seconds >= PilotDeadline.seconds
                                && $0.emptyAnswer == true))
                }),
                try next(prefix, plan: plan, version: version).trial == row.trial
            else { throw invalid }
            prefix.append(row)
        }
    }
    static func inventory(_ rows: [TrialResult], version: Int = 2) -> [Trial] {
        let seeds = starting(version)
        return seeds.map(\.trial) + rows.dropFirst(seeds.count).map(\.trial)
    }
}
