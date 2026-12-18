import Foundation

/// Nil revision is the exact Studio 3.0 planner. No simulation state enters here.
enum SearchRevision: String, Codable, Sendable {
    case efficient = "3.1"
    case cautious = "3.1-guarded"
    case adaptive = "3.2"
    case guarded = "3.2-guarded"

    case observed = "3.3"
    case observedGuarded = "3.3-guarded"

    case controlled = "3.4"
    case controlledGuarded = "3.4-guarded"
    var compares: Bool { self == .controlled || self == .controlledGuarded }
    var measuresItems: Bool { compares || self == .observed || self == .observedGuarded }
    var usesJointSearch: Bool { measuresItems || self == .adaptive || self == .guarded }
    var checksTiming: Bool {
        self == .cautious || self == .guarded || self == .observedGuarded || self == .controlledGuarded
    }

    func plan(_ round: SearchRound, gaps: [StudioAxis]) throws -> SearchStep {
        let options = round.domain.options
        guard options.method == .portfolio, !round.rows.isEmpty else {
            return try round.proposal(gaps: gaps)
        }
        if round.rows.count == 1, let id = round.domain.space.researchIndex {
            return SearchStep(
                index: id, method: .coordinate,
                reason: "Controlled comparison of proposed projection mix", proposal: nil)
        }
        return try FactorSearch(round: round).choose()
    }
}

extension StudioOptions {
    // Short runs cannot amortize the broader initial exploration.
    var useJointSearch: Bool { budget > 8 && planner?.usesJointSearch == true }
}

struct FactorSearch {
    let round: SearchRound
    func choose() throws -> SearchStep {
        let domain = round.domain
        let options = domain.options
        let space = domain.space
        let rows = round.rows
        let goals = round.goals
        let measured = rows.map { row in
            var observation = row.observation(goals: goals, base: rows.first)
            if options.observes, let base = rows.first,
                let pair = MatchedSample(row.result, against: base.result, goals: goals)
            {
                let w = pair.robustWeight
                observation.seconds = (1 - w) * observation.seconds + w * base.result.total * pair.ratio
            }
            return observation
        }
        let used = Set(measured.map(\.index))
        let history = round.prior.filter { !used.contains($0.index) }
        let all = measured + history
        let covered = Set(all.map(\.index))
        let avoid = covered.count < domain.count ? covered : used
        let eligible = all.filter { $0.eligible(goals) }.sorted {
            let x = $0.preference(goals)
            let y = $1.preference(goals)
            return x == y ? $0.index < $1.index : x > y
        }
        guard let leader = eligible.first else { return try round.proposal() }
        if rows.count == 1 && !history.isEmpty && options.budget > 2 { return try round.proposal() }
        let costs = SearchCost(rows)
        let focus = rows.first { $0.job.index == leader.index } ?? rows[rows.count - 1]
        let pivot = EvidenceChecks.assess(focus, base: rows.first, goals: goals).bottleneck
        let n = rows.count
        let data = Array(
            (Array(measured.reversed()) + eligible.filter { !used.contains($0.index) }).prefix(40))
        let modern = options.useJointSearch
        let widening =
            modern && domain.limits.permitEdits && options.axes.contains(.weights)
            && options.supported.contains(.weights)
        let model = FactorModel(
            data, space: space, goals: goals, interaction: 0.15, sharing: widening ? 1 : 0)
        let best = leader.preference(goals)
        let known = Set(space.neighbors(leader.index))
        var rng = StudioRandom(state: options.seed &+ UInt64(n) * 3571)
        let ids = pool(domain, avoid: avoid, adjacent: known, parents: eligible, rng: &rng)
        let missing = space.segments.filter { !used.contains($0.start) }
        let active = space.segment(leader.index)
        let anchor = missing.first?.start
        // Pay a larger switching penalty during the first five observations.
        let relativeCost =
            widening ? 0.06 + max(0, 0.17 - Double(n) * 0.05) : 0.11 + max(0, 0.32 - Double(n) * 0.06)
        let reference = measured[0]
        let policy =
            modern
            ? ProposalPolicy(
                goals, reference: reference, leader: leader, eligible: eligible, widening: widening)
            : nil
        let allowance = options.observes ? focus.result.allowanceDirection : nil
        let program = try options.research?.formula.map(ResearchScore.init)
        let conflict = program == nil ? false : eligible.conflicted
        var winner: SearchStep?
        for id in ids where !avoid.contains(id) && domain.admits(id) {
            let t = try space.trial(id)
            let axes = domain.changes(id, leader.index)
            let estimate = model.predict(space.features(id))
            let (kind, cost) = costs.estimate(t.profile)
            let scale = pow((costs.wait + costs.warm) / max(0.01, cost), relativeCost)
            let other = active.backend != space.segment(id).backend
            let nearby = known.contains(id)
            let uncertainty = estimate.unexplained
            let score = estimate.gain
            let risk = max(0, Double(reference.hits) / 8 - estimate.quality - 0.12 * uncertainty)
            var acquisition = (0.14 + max(-0.11, score - best) + 0.105 * uncertainty - 0.12 * risk)
            if let policy {
                acquisition = policy.priority(
                    estimate, original: acquisition, iteration: n, nearby: nearby)
            }
            var strategy = Strategy.bayes
            if nearby {
                acquisition += 0.013
                strategy = .coordinate
            }
            if !other && axes.count == 1 {
                if let allowance, axes == [.allowance], t.profile.deployment?.allowance == allowance {
                    acquisition += 0.09
                    strategy = .diagnostic
                }
                if pivot == .tool && axes == [.routing]
                    && [.repair, .finite].contains(t.profile.routing)
                {
                    acquisition += 0.115
                    strategy = .diagnostic
                }
                if pivot == .memory && axes == [.cache] && t.profile.compactKV {
                    acquisition += 0.20
                    strategy = .diagnostic
                }
            }
            if let program {
                acquisition += program.adjustment { signal in
                    switch signal {
                    case .progress: Double(n) / Double(options.budget)
                    case .uncertainty: uncertainty
                    case .gain: score - best
                    case .quality: estimate.quality
                    case .risk: risk
                    case .nearby: nearby ? 1 : 0
                    case .restart: kind == .restart ? 1 : 0
                    case .build: kind == .build ? 1 : 0
                    case .cost: cost / (cost + max(0.01, costs.warm + costs.wait))
                    case .changes: Double(axes.count) / Double(StudioAxis.allCases.count)
                    case .switching: other ? 1 : 0
                    case .conflict: conflict ? 1 : 0
                    case .pressure: pivot == .memory ? 1 : 0
                    }
                }
            }
            if id == anchor && n >= min(4, options.budget - missing.count) {
                acquisition += 1
                strategy = .anchor
            }
            let priority = Int((1e6 * acquisition * scale).rounded())
            if let incumbent = winner?.proposal, incumbent.priority >= priority { continue }
            let bid = Bid(
                strategy: strategy, parent: leader.index, pivot: pivot, changed: axes, costClass: kind,
                predictedSeconds: Int(cost.rounded()), expectedPoints: Int((100 * score).rounded()),
                uncertainty: Int((100 * uncertainty).rounded()), priority: priority)
            let changes =
                ([other ? space.segment(id).backend.label : nil].compactMap { $0 } + axes.map(\.rawValue))
                .joined(separator: ", ")
            winner = SearchStep(
                index: id, method: strategy.method,
                reason: strategy.rawValue + " from #\(leader.index) · " + changes, proposal: bid)
        }
        if let winner { return winner }
        return try round.proposal()
    }
    private func pool(
        _ domain: Domain, avoid: Set<Int>, adjacent: Set<Int>, parents: [PilotObservation],
        rng: inout StudioRandom
    ) -> [Int] {
        let space = domain.space
        if space.count <= 512 { return Array(0..<space.count) }
        var ids = adjacent.union(space.segments.map(\.start))
        let top = Array(parents.prefix(8).map(\.index))
        ids.formUnion(domain.offspring(top, rng: &rng))
        for i in top.prefix(3) { ids.formUnion(space.neighbors(i)) }
        for _ in 0..<768 where ids.count < 384 {
            let i = rng.pick(space.count)
            if domain.admits(i) && !avoid.contains(i) { ids.insert(i) }
        }
        return ids.sorted()
    }
}
