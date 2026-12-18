import Foundation

struct SearchRound {
    let domain: Domain
    let goals: Experiment
    let rows: [StudioRow]
    let prior: [PilotObservation]

    func proposal(gaps: [StudioAxis] = []) throws -> SearchStep {
        let space = domain.space
        let o = domain.options
        let current = rows.map { $0.observation(goals: goals, base: rows.first) }
        let used = Set(current.map(\.index))
        let history = prior.filter { !used.contains($0.index) }
        let observations = current + history
        let covered = Set(observations.map(\.index))
        let avoid = covered.count < domain.count ? covered : used
        let costs = SearchCost(rows)
        let ranked = observations.filter { $0.eligible(goals) }.sorted {
            let a = $0.preference(goals)
            let b = $1.preference(goals)
            return a == b ? $0.index < $1.index : a > b
        }
        let leader = ranked.first?.index ?? 0
        let base = space.features(leader)
        let reference = ranked.first?.preference(goals) ?? 0
        let relevant = rows.first { $0.job.index == leader } ?? rows.last
        let focus = relevant.map { EvidenceChecks.assess($0, base: rows.first, goals: goals).bottleneck }
        func fixed(_ id: Int, _ strategy: Strategy, _ explanation: String, from parent: Int? = nil)
            throws -> SearchStep
        {
            let t = try space.trial(id)
            let (kind, seconds) = costs.estimate(t.profile)
            let bid = Bid(
                strategy: strategy, parent: parent ?? leader, pivot: focus,
                changed: domain.changes(id, parent ?? leader),
                costClass: kind, predictedSeconds: Int(seconds.rounded()), expectedPoints: 0,
                uncertainty: 100, priority: 0)
            return SearchStep(index: id, method: strategy.method, reason: explanation, proposal: bid)
        }
        if rows.isEmpty { return try fixed(0, .anchor, "Measure the unedited starting profile.") }
        guard let first = (0..<space.count).first(where: { !avoid.contains($0) && domain.admits($0) })
        else {
            throw AppFailure("No unmeasured interventions remain.")
        }
        if o.method == .grid {
            return try fixed(first, .grid, "Next valid configuration in registry order.")
        }
        if rows.count == 1, o.budget > 2,
            let previous = ranked.first(where: { !used.contains($0.index) && $0.index != 0 })
        {
            return try fixed(previous.index, .retest, "Verify the strongest compatible previous result.")
        }
        let missing = space.segments.filter { !used.contains($0.start) }
        let n = min(domain.count, o.budget)
        if let next = missing.first, rows.count >= min(3, max(1, n - missing.count)) {
            return try fixed(
                next.start, .anchor, "Isolate " + next.backend.label + " on the unchanged model.")
        }
        if ranked.isEmpty {
            return try fixed(
                first, .grid, "Probe the next setting after a limit or incomplete observation.")
        }
        if !gaps.isEmpty {
            var best: (id: Int, origin: Int, axis: StudioAxis, cost: Double)?
            for parent in current.reversed() where parent.eligible(goals) {
                for id in space.neighbors(parent.index) where !used.contains(id) && domain.admits(id) {
                    guard space.segment(id).backend == space.segment(parent.index).backend,
                        let axis = domain.changes(parent.index, id).first, gaps.contains(axis)
                    else { continue }
                    let (_, cost) = costs.estimate(try space.trial(id).profile)
                    if cost < (best?.cost ?? .infinity) { best = (id, parent.index, axis, cost) }
                }
            }
            if let match = best {
                return try fixed(
                    match.id, .design,
                    "Check " + match.axis.rawValue + " alone before declaring a plateau.",
                    from: match.origin)
            }
        }
        var rng = StudioRandom(state: o.seed &+ UInt64(rows.count) &* 7919)
        let children = domain.offspring(Array(ranked.prefix(8).map(\.index)), rng: &rng)
        var ids = Set(space.neighbors(leader)).union(children)
        ids.insert(first)
        if let last = rows.last { ids.formUnion(space.neighbors(last.job.index)) }
        for _ in 0..<96 { ids.insert(rng.pick(space.count)) }
        let training =
            Array(current.reversed()) + Array(ranked.filter { !used.contains($0.index) }.prefix(12))
            + Array(history.suffix(12)).filter { !$0.eligible(goals) }
        let model = ResponseModel(space: space, history: training, goals: goals)
        let front = PilotObservation.frontier(Array(ranked.prefix(40))).prefix(12).map {
            space.features($0.index)
        }
        let vectors = observations.map { space.features($0.index) }
        let levels = base.indices.map { i in Set(vectors.map { $0[i] }) }
        let rules = StrategyRule.registry.filter {
            o.method == .portfolio || $0.strategy.method == o.method
        }
        let weights = Dictionary(
            uniqueKeysWithValues: rules.map {
                ($0.strategy, StrategyScore($0.strategy, observations).weight(observations.count))
            })
        var best: SearchStep?
        for id in ids.sorted() where !avoid.contains(id) && domain.admits(id) {
            let trial = try space.trial(id)
            let features = space.features(id)
            let axes = domain.changes(id, leader)
            let (kind, seconds) = costs.estimate(trial.profile)
            let distance = front.map { p in zip(features, p).filter { $0 != $1 }.count }.min() ?? 0
            let estimate = model.predict(features)
            let changes = base.indices.filter { base[$0] != features[$0] }
            let sensitivity = changes.map { model.sensitivity[$0] }.max() ?? 0
            let novelty = changes.filter { !levels[$0].contains(features[$0]) }.count
            let opportunity = Opportunity(
                index: id, axes: axes, backendChange: base[0] != features[0], kind: kind,
                seconds: seconds,
                estimate: estimate, diversity: min(1, Double(distance) / 4), sensitivity: sensitivity,
                untestedValues: novelty,
                predictedGain: max(0, estimate.utility - reference), genes: children.contains(id),
                diagnosis: diagnosticValue(focus, trial, axes, base[0] != features[0], kind))
            // Spend time on credible gains and information. Favour inexpensive
            // interventions, then expand when marginal local returns stall.
            for rule in rules {
                guard let appeal = rule.score(opportunity) else { continue }
                let risk = max(
                    0.2,
                    1 - 1.7
                        * max(
                            0,
                            Double(ranked[0].hits) / 8 - estimate.accuracy - 0.15 * estimate.uncertainty)
                )
                let scale = kind == .build && rows.count < 6 ? 0.20 : 1.0
                let priority = Int(
                    (100000 * appeal * (weights[rule.strategy] ?? 1) * risk * scale / max(0.1, seconds))
                        .rounded())
                guard priority > (best?.proposal?.priority ?? -1) else { continue }
                let bid = Bid(
                    strategy: rule.strategy, parent: leader, pivot: focus, changed: axes,
                    costClass: kind,
                    predictedSeconds: Int(seconds.rounded()),
                    expectedPoints: Int((100 * estimate.utility).rounded()),
                    uncertainty: Int((100 * estimate.uncertainty).rounded()), priority: priority)
                let change =
                    ([opportunity.backendChange ? trial.profile.deployment?.backend.label : nil]
                    .compactMap { $0 } + axes.map(\.rawValue)).joined(separator: ", ")
                let why =
                    (focus?.rawValue ?? "Explore") + " · " + rule.strategy.rawValue
                    + " from #\(leader) · " + change
                best = SearchStep(index: id, method: rule.strategy.method, reason: why, proposal: bid)
            }
        }
        if let best { return best }
        return try fixed(
            first, .grid, "No admissible proposal from the chosen strategy. Expand coverage.")
    }

    private func diagnosticValue(
        _ reason: Bottleneck?, _ t: Trial, _ axes: [StudioAxis], _ switched: Bool,
        _ kind: InterventionCost
    ) -> Double {
        guard !switched, axes.count == 1 else { return 0 }
        switch reason {
        case .tool where axes == [.routing]:
            return t.profile.routing == .repair ? 0.65 : (t.profile.routing == .finite ? 0.45 : 0)
        case .output where axes == [.thinking] && t.profile.deployment?.concise == true: return 0.7
        case .memory where axes == [.cache] && t.profile.compactKV: return 0.75
        case .correctness where axes == [.effort] && t.effort == .high: return 0.4
        case .startup where kind == .request: return 0.1
        default: return 0
        }
    }
}
