import Foundation

struct StudyReview: Codable, Sendable {
    struct Effect: Codable, Sendable {
        let setting: String
        let pairs: Int
        let medianAbsolutePoints: Double
    }
    struct Diagnosis: Codable, Sendable {
        let index: Int
        let assessment: Assessment
        var paired: PairedEstimate?
    }
    let stop: StopReason
    let rawSpace, activeSpace, historyCount, repeatCount, reused: Int
    let preparation, requests, build, activation, warmup, retryWait: Double
    let firstScreenGain: Double?
    let validatedAtSeconds: Double?
    let measuredReplies: Int
    let strategies: [StrategyScore]
    let effects: [Effect]
    let diagnostics: [Diagnosis]
    let limitingFactor: Bottleneck?
    let persistentPlateau: Bool
    let nextAction: String
    let agentEligible: Bool
    let signals: ObservationSummary?
    let controlled: ControlledResult?

    init(run: Campaign, unstable: Bool, validated: Bool) throws {
        signals = run.plan.options.observes ? ObservationSummary(run) : nil
        let orchestrator = try Orchestrator(run)
        controlled = orchestrator.comparison?.result(run)
        let domain = orchestrator.domain
        let rows = orchestrator.pilots
        let goals = run.plan.goals
        let observations = rows.map { $0.observation(goals: goals, base: rows.first) }
        let phases = run.rows.compactMap(\.execution)
        let results = rows.map {
            Diagnosis(
                index: $0.job.index,
                assessment: EvidenceChecks.assess($0, base: rows.first, goals: goals),
                paired: domain.options.planner?.compares == true && $0.job.index != 0
                    ? PairedEstimate(orders: [(rows[0].result, $0.result)], goals: goals) : nil)
        }
        diagnostics = results
        preparation = run.rows.reduce(0) { $0 + $1.setupSeconds }
        requests = run.rows.reduce(0) { $0 + $1.result.total }
        activation = phases.reduce(0) { $0 + $1.activation }
        build = phases.reduce(0) { $0 + $1.build }
        warmup = phases.reduce(0) { $0 + $1.warmup }
        reused = phases.filter(\.reused).count
        retryWait = results.reduce(0) { $0 + $1.assessment.retryWait }
        var time = 0.0
        var first: Double?
        for row in run.rows {
            time += row.cost
            if row.job.stage == .pilot, first == nil,
                (row.observation(goals: goals, base: rows.first).benefit ?? 0) > 0
            {
                first = time
            }
        }
        firstScreenGain = first
        validatedAtSeconds = validated ? time : nil
        measuredReplies = run.rows.reduce(0) { $0 + $1.result.samples.count }
        strategies = Strategy.allCases.map { StrategyScore($0, observations) }.filter { $0.attempts > 0 }
        rawSpace = domain.space.count
        activeSpace = domain.count
        historyCount = run.prior.count
        repeatCount = run.prior.reduce(0) { $0 + max(0, ($1.repeats ?? 1) - 1) }
        effects = Self.matched(observations, domain: domain, goals: goals)
        let reason = orchestrator.stop
        stop = reason
        let stalled = orchestrator.stalled
        persistentPlateau = stalled
        let leader = observations.filter { $0.eligible(goals) }.max {
            $0.preference(goals) < $1.preference(goals)
        }
        let bottleneck = results.first { $0.index == leader?.index }?.assessment.bottleneck
        limitingFactor = bottleneck
        let enabled =
            Set(domain.options.supported).isSubset(of: Set(domain.options.axes))
            && Set(domain.options.backends) == Set(run.plan.device.available)
            && (domain.limits.permitEdits
                || !domain.options.supported.contains { $0.costClass == .build })
        let enough =
            orchestrator.untested.isEmpty && (run.seen.count == domain.count || stalled)
        let controlledSearch = domain.options.planner?.compares == true
        let samples = rows.flatMap(\.result.samples)
        let brokenProvider = samples.isEmpty || samples.contains { $0.emptyAnswer == true || $0.deadline == true }
        let missingTelemetry = controlledSearch && (samples.isEmpty || samples.contains { $0.trace == nil })
        let legacyEligible =
            domain.options.planner == nil && enabled && enough && run.plan.options.protectedRun
            && !run.resumed && !unstable && !validated
            && !run.at(.final).isEmpty && leader != nil && reason != .time
        agentEligible = legacyEligible || Self.controlledResearchEligible(
            controlled: controlledSearch, enabled: enabled, enough: enough,
            protected: run.plan.options.protectedRun, resumed: run.resumed,
            unstable: unstable, validated: validated, hasFinal: !run.at(.final).isEmpty,
            hasLeader: leader != nil, stop: reason, brokenProvider: brokenProvider,
            missingTelemetry: missingTelemetry)
        if unstable {
            nextAction = "Repeat under steady power and temperature."
        } else if validated {
            nextAction = "Review the three protected comparisons before switching."
        } else if controlledSearch && brokenProvider {
            nextAction = "Check the provider and repeat failed or truncated requests before judging the supported space."
        } else if missingTelemetry {
            nextAction = "Restore request telemetry and repeat the matched check before investigating a new intervention."
        } else if !enabled {
            nextAction = "Explore disabled dimensions or backends before judging convergence."
        } else if reason == .time {
            nextAction = "Increase the exploration time if the tradeoff is worthwhile."
        } else if agentEligible {
            nextAction = controlledSearch
                ? "Supported checks stalled under these conditions. Review a bounded investigation after a second independent protected search."
                : "Confirm with a fresh protected run before escalation."
        } else if controlledSearch && reason == .budget {
            nextAction = "The screening budget ended before evidence supported a stall. Review remaining feasible checks."
        } else if reason == .plateau {
            nextAction = "Change the search seed or expand the matched comparisons."
        } else if !domain.options.protectedRun {
            nextAction = "Run protected validation before considering a switch."
        } else {
            nextAction = "Use compatible history to explore previously untested settings."
        }
    }

    /// Deliberately separate from replay policy for nil-planner campaigns.
    static func controlledResearchEligible(
        controlled: Bool, enabled: Bool, enough: Bool, protected: Bool,
        resumed: Bool, unstable: Bool, validated: Bool, hasFinal: Bool, hasLeader: Bool,
        stop: StopReason, brokenProvider: Bool, missingTelemetry: Bool
    ) -> Bool {
        controlled && enabled && enough && protected && !resumed && !unstable && !validated
            && hasFinal && hasLeader && [.coverage, .plateau].contains(stop)
            && !brokenProvider && !missingTelemetry
    }

    static func matched(_ observations: [PilotObservation], domain: Domain, goals: Experiment)
        -> [Effect]
    {
        var changes = [String: [Double]]()
        let valid = observations.filter { $0.eligible(goals) }
        let vectors = valid.map { domain.space.features($0.index) }
        for i in valid.indices {
            for j in 0..<i {
                var changed: Int?
                for index in vectors[i].indices where vectors[i][index] != vectors[j][index] {
                    if changed != nil {
                        changed = nil
                        break
                    }
                    changed = index
                }
                guard let first = changed else { continue }
                let axis = first == 0 ? "Backend" : StudioAxis.allCases[first - 1].rawValue
                let delta = valid[i].preference(goals) - valid[j].preference(goals)
                changes[axis, default: []].append(100 * abs(delta))
            }
        }
        return changes.keys.sorted().map { key in
            let points = changes[key] ?? []
            return Effect(
                setting: key, pairs: points.count, medianAbsolutePoints: TrialResult.middle(points))
        }
    }
}

/// Keep the legacy aggregate gates and add separate pass and tool checks.
/// A pooled gain cannot hide a regression in a protected subgroup.
extension PairedEvidence {
    static func protectedSubsets(_ trial: TrialResult, _ control: TrialResult, toolIDs: Set<String>)
        -> Bool
    {
        for pass in 0..<2 {
            let a = trial.samples.filter { $0.pass == pass && $0.correct }
            let b = control.samples.filter { $0.pass == pass && $0.correct }
            if a.count < b.count
                || a.filter({ toolIDs.contains($0.prompt) }).count
                    < b.filter({ toolIDs.contains($0.prompt) }).count
            {
                return false
            }
        }
        return true
    }
}
