import Foundation

/// Transfer only first-round data for exactly reproducible deployments. Coordinates
/// are local to a plan. Resolve by comparing the reconstructed trial identities.
enum Experience {
    static func compatible(_ a: CampaignPlan, _ b: CampaignPlan) -> Bool {
        a.options.research == b.options.research && a.version == 3 && b.version == 3
            && a.options.source == b.options.source && a.device == b.device
            && a.bankHash == b.bankHash && a.suiteHash == b.suiteHash
            && a.goals.maximumGiB == b.goals.maximumGiB
    }
    static func history(_ plan: CampaignPlan, from runs: [Campaign]) throws -> [PilotObservation] {
        guard plan.options.useHistory else { return [] }
        let domain = try Domain(plan.options)
        var groups = [Int: [PilotObservation]]()
        for run in runs
        where run.finished && !run.resumed && run.stableConditions && compatible(plan, run.plan) {
            let old = try ParameterSpace(run.plan.options)
            let pilots = run.at(.pilot)
            for row in pilots {
                guard let id = domain.translate(row.job.index, from: old),
                    try domain.space.trial(id) == row.result.trial,
                    row.result.samples.map(\.prompt) == plan.pilotIDs
                else { continue }
                var observation = row.observation(goals: plan.goals, base: pilots.first)
                observation.index = id
                if plan.options.observes, observation.complete {
                    observation.previousHits = row.result.samples.enumerated().reduce(UInt8(0)) {
                        $1.element.correct ? $0 | (1 << $1.offset) : $0
                    }
                }
                if pilots.first?.job.trial != (try domain.space.trial(0)) {
                    observation.learnedBy = nil
                    observation.benefit = nil
                }
                groups[id, default: []].append(observation)
            }
        }
        return groups.keys.sorted().compactMap { key in
            guard let values = groups[key], var p = values.first else { return nil }
            let scores = values.map { max(0, $0.preference(plan.goals)) }
            let mean = scores.reduce(0, +) / Double(scores.count)
            p.repeats = values.count
            p.previousHits = values.compactMap(\.previousHits).first
            p.variance =
                scores.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(max(1, values.count - 1))
            p.seconds = TrialResult.middle(values.map(\.seconds))
            p.first = TrialResult.middle(values.map(\.first))
            p.rate = TrialResult.middle(values.map(\.rate))
            p.hits = Int(TrialResult.middle(values.map { Double($0.hits) }).rounded(.down))
            p.peak = values.map(\.peak).max() ?? p.peak
            p.complete = values.allSatisfy(\.complete)
            return p
        }
    }
}
