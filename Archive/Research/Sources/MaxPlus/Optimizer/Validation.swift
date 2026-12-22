import Foundation

struct PairedEvidence: Codable, Sendable {
    let reference: String
    let gained, lost: Int
    let meanSeconds, lower, upper: Double
    let hitLower, hitUpper: Double
    let passes: Bool
    var subsetPassed: Bool?

    /// Pair by question across both orders. Resample whole questions so two
    /// observations of one question are never counted as two independent items.
    init(
        _ candidate: TrialResult, against base: TrialResult, label: String, plan: Experiment,
        seed: UInt64, toolIDs: [String]? = nil
    ) {
        reference = label
        let pairs = Array(zip(candidate.samples, base.samples))
        gained = pairs.filter { $0.0.correct && !$0.1.correct }.count
        lost = pairs.filter { !$0.0.correct && $0.1.correct }.count
        let delta = pairs.map { a, b in
            (a.seconds - b.seconds, Double((a.correct ? 1 : 0) - (b.correct ? 1 : 0)))
        }
        var blocks = [(Double, Double)]()
        let count = Corpus.combined.count
        for i in 0..<count {
            let a = delta[i]
            let b = delta[ProbeOrder.secondPassOffset(for: i, count: count)]
            blocks.append(((a.0 + b.0) / 2, (a.1 + b.1) / 2))
        }
        meanSeconds = (candidate.total - base.total) / Double(Stage.final.replyCount)
        var rng = StudioRandom(state: seed)
        var timings = [Double]()
        var quality = [Double]()
        for _ in 0..<1000 {
            var time = 0.0
            var hits = 0.0
            for _ in blocks {
                let b = blocks[rng.pick(blocks.count)]
                time += b.0
                hits += b.1
            }
            timings.append(time / Double(count))
            quality.append(hits / Double(count))
        }
        timings.sort()
        quality.sort()
        lower = timings[24]
        upper = timings[974]
        hitLower = quality[24]
        hitUpper = quality[974]
        let control = TrialResult(trial: AutoSelection.baseline, samples: base.samples)
        let eligible =
            AutoSelection.winner([control, candidate], plan: plan, protectRegression: true)?.trial
            == candidate.trial
        subsetPassed = toolIDs.map { Self.protectedSubsets(candidate, base, toolIDs: Set($0)) }
        passes = eligible && upper <= 0 && subsetPassed != false
    }
}

struct CampaignReport: Codable, Sendable {
    struct Comparison: Codable, Sendable {
        let index: Int
        let key: String
        let comparisons: [PairedEvidence]
    }
    let frontier: [PilotObservation]
    let coverage, total: Int
    let checks: [Comparison]
    let winner: Trial?
    let unstable: Bool
    let summary: String
    let outstandingAxes: [String]
    let agentReview: Bool
    let methods: [String]
    let persistentMisses: [String]
    var study: StudyReview?
    var proofResult: ProofResult?
    var tuning: TuneDecision?
}

extension Campaign {
    func report(previous: Campaign? = nil) throws -> CampaignReport {
        try validate()
        if let intent = plan.intent { return intent.report(self) }
        if let proof = plan.proof { return proof.report(self) }
        let config = plan.options
        let space = try ParameterSpace(config)
        let total = plan.version == 3 ? try Domain(config).count : space.count
        let coverage = seen.count
        let missing =
            config.supported.filter { !config.axes.contains($0) }.map(\.rawValue)
            + plan.device.available.filter { !config.backends.contains($0) }.map(\.label)
        var unstable = !stableConditions
        var comparisons = [CampaignReport.Comparison]()
        var best: TrialResult?
        if let open = at(.opening).first?.result, let close = at(.closing).first?.result,
            let start = at(.origin).first?.result
        {
            unstable = unstable || max(open.total, close.total) > 1.15 * min(open.total, close.total)
            for row in at(.final) {
                let result = row.result
                let checks = [
                    ("Opening Max Plus", open), ("Starting model", start), ("Closing Max Plus", close),
                ].map { name, control in
                    PairedEvidence(
                        result, against: control, label: name, plan: plan.goals,
                        seed: plan.version == 3 ? 314159 : config.seed,
                        toolIDs: plan.version == 3 ? plan.toolIDs : nil)
                }
                comparisons.append(.init(index: row.job.index, key: result.id, comparisons: checks))
                if !unstable, checks.allSatisfy(\.passes),
                    AutoSelection.utility(result, plan.goals)
                        > (best.map { AutoSelection.utility($0, plan.goals) } ?? -1)
                {
                    best = result
                }
            }
        }
        let methods = Set(at(.pilot).compactMap { $0.job.proposal?.method.rawValue }).sorted()
        let leaders =
            config.usesRacing
            ? Racing(run: self).shortlist(.check, limit: 3) : survivors(through: .check, limit: 3)
        let items =
            plan.design == nil
            ? AdaptiveScreen.ids
            : [Stage.pilot, .cut, .check].flatMap { at($0).first?.job.screen ?? [] }
        let persistent = items.filter { id in
            !leaders.isEmpty
                && leaders.allSatisfy { index in
                    rows.filter { $0.job.index == index && !$0.job.stage.full }.flatMap(\.result.samples)
                        .contains { $0.prompt == id && !$0.correct }
                }
        }
        var review = false
        let study =
            plan.version == 3
            ? try StudyReview(run: self, unstable: unstable, validated: best != nil) : nil
        if plan.version == 2, coverage == total, missing.isEmpty, config.protectedRun, !unstable,
            !resumed, best == nil,
            !comparisons.isEmpty,
            let previous, previous.id != id, previous.date < date, !previous.resumed,
            previous.plan.options.protectedRun,
            try previous.plan.context() == plan.context(), let priorReport = try? previous.report(),
            !priorReport.unstable, priorReport.coverage == total, priorReport.winner == nil,
            !priorReport.checks.isEmpty
        {
            review = true
        }
        if (config.planner == nil || config.planner?.compares == true), let study, study.agentEligible, let previous, previous.id != id,
            previous.date < date,
            try previous.plan.context() == plan.context(), let last = try? previous.report().study,
            last.agentEligible, study.limitingFactor == last.limitingFactor,
            previous.plan.options.seed != plan.options.seed
                || previous.plan.options.method != plan.options.method || coverage == total
        {
            review = true
        }
        let summary: String
        if !config.protectedRun {
            summary =
                unstable
                ? "Power or thermal change · Excluded from search history"
                : "Screening only · No deployable result"
        } else if unstable {
            summary = "Recheck under stable power, temperature and control timing"
        } else if let best {
            summary = "Validated improvement · " + best.trial.label
        } else if review {
            summary =
                plan.version == 3
                ? "Repeated stall · Review the agent brief"
                : "Repeated validation after full coverage · Agent review recommended"
        } else if coverage < total {
            summary = "Keep Max Plus · \(total-coverage) configurations untested"
        } else if !missing.isEmpty {
            summary = "Enable more dimensions before agent review"
        } else {
            summary = "No validated gain · Repeat a fresh protected search"
        }
        return CampaignReport(
            frontier: frontier, coverage: coverage, total: total, checks: comparisons,
            winner: best?.trial,
            unstable: unstable, summary: summary, outstandingAxes: missing, agentReview: review,
            methods: methods, persistentMisses: persistent, study: study)
    }
}
