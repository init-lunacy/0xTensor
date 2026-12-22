import Foundation

extension ProviderSettings {
    func matches(_ trial: Trial, proof: Bool) -> Bool {
        if let splash {
            return provider == "splash" && verification == "native-status"
                && prefix_cache_policy == (proof ? "fresh-process" : "persistent")
                && splash.matches(trial.profile, proof: proof)
        }
        guard let config = trial.profile.deployment else { return false }
        switch config.backend {
        case .llama:
            return provider == "llama.cpp" && verification == "native-startup"
                && threads == config.threads && (threads_batch == nil || threads_batch == config.threads)
                && prefix_cache_policy == (proof ? "disabled-for-proof" : "provider-default")
        case .mlxLM:
            return provider == "mlx-lm" && verification == "provider-applied"
                && prefill_step_size == (config.prefill ?? 256)
                && (prefix_cache_policy == "none" || (!proof && prefix_cache_policy == "scoped"))
        default: return false
        }
    }
}

/// Version 4 uses actual trials. Coordinates in this small comparison are local to the
/// frozen list. No dependence on the feature order used by prior search revisions.
struct ProfileProof: Codable, Equatable, Sendable {
    enum Goal: String, Codable, CaseIterable, Sendable {
        case completion = "Faster replies"
        case firstText = "Faster first text"

        func time(_ sample: TrialSample) -> Double? {
            self == .completion ? sample.seconds : sample.visibleSeconds
        }
        func mean(_ row: TrialResult) -> Double? {
            let values = row.samples.compactMap(time)
            guard !values.isEmpty, values.count == row.samples.count else { return nil }
            return values.reduce(0, +) / Double(values.count)
        }
    }

    let baseline: Trial
    let goal: Goal
    let candidates: [Trial]
    let minimumGain: Int

    init(baseline: Trial, goal: Goal, minimumGain: Int = 3, explore: Bool = false) throws {
        guard let current = baseline.profile.deployment,
            current.backend == .llama || current.backend == .mlxLM else {
            throw AppFailure("The previous guided comparison requires GGUF or MLX-LM. For Max Plus, use Auto Tune.")
        }
        try current.validate(baseline.profile)
        self.baseline = baseline
        self.goal = goal
        self.minimumGain = minimumGain
        let values = current.backend == .llama ? [6, 4, 2, 8] : [512, 256, 128]
        let alternatives = values.compactMap { value -> Trial? in
            var profile = baseline.profile
            if current.backend == .llama { profile.deployment?.threads = value }
            else { profile.deployment?.prefill = value == 256 ? nil : value }
            return profile == baseline.profile ? nil : Trial(profile: profile, effort: baseline.effort)
        }
        candidates = explore ? alternatives : Array(alternatives.prefix(1))
    }

    var options: StudioOptions {
        var o = StudioOptions.adaptive
        if let current = baseline.profile.deployment {
            o.source = current.source
            o.backends = [current.backend]
        }
        o.tuning?.permitEdits = false
        o.axes = o.supported
        o.strictFloor = true
        o.useHistory = false
        o.finalists = 1
        o.budget = candidates.count + 2
        return o
    }

    func validate(_ plan: CampaignPlan) throws {
        let expected = try Self(baseline: baseline, goal: goal, minimumGain: minimumGain,
                                explore: candidates.count > 1)
        guard self == expected, options == plan.options, (3...30).contains(minimumGain),
              !candidates.isEmpty, plan.goals.shortlist == nil else {
            throw AppFailure("The proposed comparison or its limits changed.")
        }
        for candidate in candidates { try candidate.profile.deployment?.validate(candidate.profile) }
    }

    private var screen: [Trial] { [baseline] + candidates + [baseline] }
    var replyLimit: Int { screen.count * Stage.pilot.replyCount + 3 * Stage.final.replyCount }
    var warmups: Int { screen.count + 3 }

    /// Two repeated reference screens measure same-setting noise before any holdout opens.
    func finalist(_ run: Campaign) -> (index: Int, trial: Trial, floor: Double)? {
        let rows = run.at(.pilot)
        guard rows.count == screen.count,
            rows.allSatisfy({ !$0.result.samples.contains { $0.deadline == true } }),
            let first = goal.mean(rows[0].result), let last = goal.mean(rows[rows.count-1].result)
        else { return nil }
        let best = min(first, last)
        let noise = abs(first - last) / best
        guard best > 0, noise <= 0.15 else { return nil }
        let floor = max(Double(minimumGain) / 100, noise)
        let hits = max(rows[0].result.hits, rows[rows.count-1].result.hits)
        var fastest = best * (1 - floor)
        var choice: (Int, Trial, Double)?
        for i in candidates.indices {
            let row = rows[i + 1].result
            guard row.hits >= hits, row.peak <= Double(run.plan.goals.maximumGiB),
                let time = goal.mean(row), time < fastest else { continue }
            fastest = time
            choice = (i, candidates[i], floor)
        }
        return choice
    }

    func next(in run: Campaign) -> JobSpec? {
        guard run.stableConditions else { return nil }
        let n = run.rows.count
        if n < screen.count {
            return JobSpec(stage: .pilot, index: n, trial: screen[n])
        }
        guard let selected = finalist(run) else { return nil }
        switch n - screen.count {
        case 0: return JobSpec(stage: .opening, index: -1, trial: baseline)
        case 1: return JobSpec(stage: .final, index: selected.index, trial: selected.trial)
        case 2: return JobSpec(stage: .closing, index: -1, trial: baseline)
        default: return nil
        }
    }
}
