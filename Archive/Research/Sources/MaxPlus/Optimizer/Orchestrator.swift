import Foundation

enum StopReason: String, Codable, Sendable {
    case exploring = "Exploring"
    case budget = "Pilot limit"
    case time = "Time limit"
    case coverage = "All active settings screened"
    case plateau = "Diminishing returns"
}

struct Orchestrator {
    let run: Campaign
    let domain: Domain
    let pilots: [StudioRow]
    init(_ campaign: Campaign) throws {
        run = campaign
        domain = try Domain(campaign.plan.options)
        pilots = campaign.at(.pilot)
    }

    /// Derive one job from an immutable prefix. Execution, resume, replay and
    /// simulation all enter here. Nothing below launches an engine.
    func next() throws -> JobSpec? {
        if let proof = run.plan.proof { return proof.next(in: run) }
        if run.rows.isEmpty {
            try validatePrior()
            if domain.options.protectedRun { return try job(.opening, -1) }
        }
        let last = run.rows.last?.job.stage
        if (last == nil || last == .opening || last == .pilot) && stop == .exploring {
            return try nextPilot()
        }

        let elimination = shortlist(after: .pilot, count: pilots.count)
        let cuts = run.at(.cut).count
        if cuts < elimination.count { return try job(.cut, elimination[cuts]) }

        var validation = shortlist(after: .cut, count: cuts)
        if let test = comparison, test.reason == nil {
            let block = run.at(.crossover).count
            if block < test.order.count {
                var next = try job(.crossover, test.order[block])
                next.block = block
                if block >= 2, let items = next.screen { next.screen = Array(items.reversed()) }
                return next
            }
            if test.result(run).replace, let i = validation.firstIndex(of: test.reference) {
                validation[i] = test.challenger
            }
        }
        let checks = run.at(.check).count
        if checks < validation.count { return try job(.check, validation[checks]) }
        guard domain.options.protectedRun else { return nil }
        return try nextProtectedJob()
    }

    private func nextPilot() throws -> JobSpec {
        let o = domain.options
        let round = SearchRound(
            domain: domain, goals: run.plan.goals, rows: pilots, prior: run.prior)
        let gaps = o.planner == nil && o.method == .portfolio && lowReturn ? untested : []
        let step = try o.planner.map { try $0.plan(round, gaps: gaps) } ?? round.proposal(gaps: gaps)
        guard domain.admits(step.index), !pilots.contains(where: { $0.job.index == step.index })
        else {
            throw AppFailure("A strategy proposed an inactive or repeated setting.")
        }
        var result = try job(.pilot, step.index)
        result.proposal = step
        return result
    }

    /// Freeze each cut on its own evidence, before looking at follow-ups.
    private func shortlist(after stage: Stage, count: Int) -> [Int] {
        let size = domain.options.cohortSize(count)
        guard domain.options.usesRacing else { return run.survivors(through: stage, limit: size) }
        let ranking = Racing(run: run)
        return ranking.grouped(ranking.shortlist(stage, limit: size), after: stage)
    }

    private func nextProtectedJob() throws -> JobSpec? {
        let o = domain.options
        if run.at(.origin).isEmpty { return try job(.origin, 0) }
        let final =
            o.usesRacing
            ? Racing(run: run).shortlist(.check, limit: o.finalists)
            : Array(
                run.survivors(through: .check, limit: o.finalists + 1).filter { $0 != 0 }.prefix(
                    o.finalists))
        let done = run.at(.final).count
        if done < final.count { return try job(.final, final[done]) }
        if run.at(.closing).isEmpty { return try job(.closing, -1) }
        return nil
    }

    private func job(_ stage: Stage, _ id: Int) throws -> JobSpec {
        JobSpec(
            stage: stage, index: id,
            trial: id < 0 ? AutoSelection.baseline : try domain.space.trial(id),
            screen: run.plan.design?.questions(for: stage, in: run.rows, prior: run.prior))
    }

    private func validatePrior() throws {
        _ = try Portfolio(domain.options, goals: run.plan.goals, prior: run.prior)
        guard
            run.prior.allSatisfy({
                domain.admits($0.index) && $0.rate < 1e8 && $0.seconds < 8 * 86400
                    && $0.first < 86401 && $0.peak < 10000
                    && (1...1_000_000).contains($0.repeats ?? 1)
                    && (0...1).contains($0.variance ?? 0) && (0...1).contains($0.benefit ?? 0)
                    && (0...10_000_000).contains($0.cost ?? 0)
            })
        else {
            throw AppFailure("Historical measurements do not fit this search.")
        }
    }

    // MARK: - Stopping evidence

    var timeout: Bool {
        let limit = domain.limits.minutes
        return limit > 0 && pilots.reduce(0) { $0 + $1.cost } >= Double(limit * 60)
    }
    var lowReturn: Bool {
        let n = domain.limits.depth.patience
        guard pilots.count >= n + 4, run.stableConditions,
            domain.space.segments.allSatisfy({ s in pilots.contains { $0.job.index == s.start } }),
            Set(pilots.compactMap { $0.job.proposal?.proposal?.strategy }).count >= 3
        else { return false }
        let goals = run.plan.goals
        let rows = pilots.map { PilotObservation($0.job.index, $0.result) }
        guard
            let best = rows.dropLast(n).filter({ $0.eligible(goals) }).max(by: {
                $0.preference(goals) < $1.preference(goals)
            })
        else { return false }
        let recent = rows.suffix(n).filter { $0.eligible(goals) }
        guard recent.count >= n / 2 else { return false }
        return !recent.contains {
            $0.hits > best.hits || $0.preference(goals) > best.preference(goals) + 0.005
        }
    }
    var untested: [StudioAxis] {
        let obs = pilots.map { PilotObservation($0.job.index, $0.result) }
        let tested = Set(StudyReview.matched(obs, domain: domain, goals: run.plan.goals).map(\.setting))
        return domain.options.supported.filter { axis in
            domain.options.axes.contains(axis) && (domain.limits.permitEdits || axis.costClass != .build)
                && !tested.contains(axis.rawValue)
        }
    }
    var stalled: Bool { domain.options.planner == nil ? lowReturn && untested.isEmpty : credibleStall }

    var stop: StopReason {
        if pilots.count < 2 { return .exploring }
        if pilots.count >= domain.count { return .coverage }
        if timeout { return .time }
        if domain.limits.pivotOnPlateau && stalled { return .plateau }
        if pilots.count >= domain.options.budget { return .budget }
        return .exploring
    }
}
