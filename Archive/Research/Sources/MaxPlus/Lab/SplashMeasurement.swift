import Foundation

extension EngineStats {
    /// Snapshot outside the reply clock. Reject resets and interference, including extra tool calls.
    func splashDelta(from before: Self, trial: Trial, actions: [String]) throws -> SplashSample {
        let invalid = AppFailure("Splash counters changed unexpectedly. Retry with an idle engine.")
        func change(_ old: Int?, _ new: Int?) throws -> Int {
            guard let old, let new, old >= 0, new >= old else { throw invalid }
            return new - old
        }
        guard let settings = effectiveProvider?.splash, settings.matches(trial.profile, proof: true),
              settings == before.effectiveProvider?.splash,
              active_requests?.isEmpty == true, before.active_requests?.isEmpty == true,
              let start = before.requests?.completed, before.requests?.submitted == start,
              requests?.completed == requests?.submitted else { throw invalid }
        let calls = try change(start, requests?.completed)
        guard try change(before.requests?.submitted, requests?.submitted) == calls,
              calls == 1 + actions.filter({ !$0.hasPrefix("Output limit") }).count else { throw invalid }
        let delta = try SplashSample(instance: settings.instance, start: start, calls: calls,
            prompt: change(before.cache?.prompt_tokens, cache?.prompt_tokens),
            reused: change(before.cache?.reused_tokens, cache?.reused_tokens),
            decoded: change(before.metrics.decode_output_tokens, metrics.decode_output_tokens),
            drafted: change(before.metrics.drafted_tokens, metrics.drafted_tokens),
            accepted: change(before.metrics.accepted_draft_tokens, metrics.accepted_draft_tokens),
            batches: change(before.scheduler?.decode_batches, scheduler?.decode_batches),
            timing: SplashTiming.since(before.metrics, metrics))
        guard delta.valid else { throw invalid }
        return delta
    }
}

extension SplashTiming {
    static func since(_ start: EngineStats.Metrics, _ end: EngineStats.Metrics) -> Self? {
        guard let p = start.prefill_wall_ms, let d = start.decode_wall_ms,
              let p1 = end.prefill_wall_ms, let d1 = end.decode_wall_ms,
              p >= 0, d >= 0, p1 >= p, d1 >= d else { return nil }
        let value = Self(prefill: (p1 - p) / 1000, decode: (d1 - d) / 1000)
        return value.valid ? value : nil
    }
}
