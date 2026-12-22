import Foundation
import Testing
@testable import MaxPlus

private let maxPlus = Trial(profile: Profile(), effort: .auto)

private func nativeSnapshot(_ n: Int, instance: String = "fresh", gpu: Int = 100,
                            verification: String = "auto", persistent: Bool = false) throws -> EngineStats {
    let digest = String(repeating: "c", count: 64)
    let json = """
    {
      "maximum_context_tokens":65536, "instance":{"id":"\(instance)"}, "gpu_share":{"percent":\(gpu)},
      "verify_rows":"\(verification)", "weights":{"released":false,"restoring":false},
      "active_requests":[], "memory_actual":{"current_bytes":123,"peak_bytes":456},
      "disk":{"persistent":\(persistent),"limit_bytes":1073741824},
      "identity":{"kv":{"format":"int8","target_model_sha256":"\(digest)"},
        "cache":{"loaded_model_layout_sha256":"\(digest)","build_id":"native",
                 "activations":"bf16","cached_states":"exact"}},
      "memory_pressure":"normal","thermal_state":"nominal",
      "requests":{"submitted":\(n),"completed":\(n)},
      "cache":{"prompt_tokens":\(500*n),"reused_tokens":\(250*n)},
      "metrics":{"drafted_tokens":\(50*n),"accepted_draft_tokens":\(20*n),
                 "decode_output_tokens":\(25*n),"draft_acceptance_rate":0.99},
      "scheduler":{"decode_batches":\(5*n)}
    }
    """
    return try JSONDecoder().decode(EngineStats.self, from: Data(json.utf8))
}

@Test func maxPlusDomainIsFiniteAndLeavesOrdinaryLaunchIntact() throws {
    let intent = try TuneIntent(baseline: maxPlus, preferences: .init())
    #expect(intent.trials.count == 8)
    #expect(intent.options.backends == [.tuned])
    #expect(intent.options.tuning?.permitEdits == false)
    #expect(intent.replyLimit == 708)
    #expect(intent.trials.allSatisfy { $0.profile.discovery?.needsBuild != true && $0.effort == .auto })
    #expect(Set(intent.trials.map(\.id)).count == 8)
    let root = URL(filePath: "/mock/Max Plus")
    #expect(try Profile().guardianArguments(at: root) == ["Start Heretic Max Plus.command"])
    #expect(try Profile().guardianArguments(at: root, proof: true).first == "--profile")
    let first = try #require(intent.candidates.first)
    #expect(try first.profile.guardianArguments(at: root, proof: true).suffix(3) == ["0","all","100"])
    var p = TunePreferences()
    p.explore = false
    #expect(try TuneIntent(baseline: maxPlus, preferences: p).candidates == [first])
    p.alternateRoute = .finite
    #expect(throws: AppFailure.self) { try TuneIntent(baseline: maxPlus, preferences: p) }
    #expect(throws: AppFailure.self) { try TuneIntent(baseline: first, preferences: .init()) }
}

@Test func workerReceiptsVerifyAppliedSettingsAndCacheIsolation() throws {
    let first = try #require(try TuneIntent(baseline: maxPlus, preferences: .init()).candidates.first)
    let status = try #require(try nativeSnapshot(1).effectiveProvider)
    #expect(status.matches(maxPlus, proof: true))
    #expect(!status.matches(maxPlus, proof: false))
    #expect(!status.matches(first, proof: true))
    #expect(try nativeSnapshot(1, gpu: 90).effectiveProvider?.matches(maxPlus, proof: true) == false)
    #expect(try nativeSnapshot(1, verification: "all").effectiveProvider?.matches(first, proof: true) == true)
    #expect(try nativeSnapshot(1, persistent: true).effectiveProvider?.matches(maxPlus, proof: true) == false)
    var missing = try nativeSnapshot(1)
    missing.identity = nil
    #expect(missing.effectiveProvider == nil)
    missing.provider_settings = status
    #expect(missing.effectiveProvider == nil)
}

@Test func splashCountersSeparateToolCallsFromInterferenceAndReset() throws {
    let before = try nativeSnapshot(7), after = try nativeSnapshot(9)
    let delta = try after.splashDelta(from: before, trial: maxPlus, actions: ["Calculator · 1+1 = 2"])
    #expect(delta.calls == 2 && delta.prompt == 1000 && delta.reused == 500)
    #expect(delta.acceptance == 0.4 && delta.batches == 10)
    #expect(throws: AppFailure.self) { try after.splashDelta(from: before, trial: maxPlus, actions: []) }
    #expect(throws: AppFailure.self) { try before.splashDelta(from: after, trial: maxPlus, actions: []) }
    #expect(throws: AppFailure.self) {
        try nativeSnapshot(8, instance: "new").splashDelta(from: before, trial: maxPlus, actions: [])
    }
    var empty = try nativeSnapshot(8)
    empty.metrics.drafted_tokens = before.metrics.drafted_tokens
    empty.metrics.accepted_draft_tokens = before.metrics.accepted_draft_tokens
    empty.scheduler = .init(decode_batches: 60)
    #expect(try empty.splashDelta(from: before, trial: maxPlus, actions: []).acceptance == nil)
    empty.metrics.drafted_tokens = nil
    #expect(throws: AppFailure.self) { try empty.splashDelta(from: before, trial: maxPlus, actions: []) }
}

@Test func launchPeakUsesFreshReversedPairsAndRetainsTheOldSchedule() throws {
    var settings = TunePreferences()
    settings.memory = 100
    settings.completion = 0
    let original = try TuneIntent(baseline: maxPlus, preferences: settings, calibration: TuneCalibration.original)
    let current = try TuneIntent(baseline: maxPlus, preferences: settings)
    #expect(original.confirmations == [.opening,.final,.closing])
    #expect(current.confirmations == [.opening,.final,.final,.closing])
    #expect(current.replyLimit == original.replyLimit + 212)
    #expect(current.warmups == original.warmups + 1)
    #expect(throws: AppFailure.self) { try TuneIntent(baseline: maxPlus, preferences: settings, calibration: "unknown") }
}

@Test func splashReplayRejectsMixedOrReusedWorkers() throws {
    let trial = maxPlus
    let settings = try #require(try nativeSnapshot(1).effectiveProvider)
    let delta = try nativeSnapshot(2).splashDelta(from: nativeSnapshot(1), trial: trial, actions: [])
    let sample = TrialSample(prompt: "screen1-01", pass: 0, correct: true, seconds: 1, firstText: 0.2,
        peakGiB: 19, decodeRate: 110, thermal: "nominal", draftAcceptance: delta.acceptance, splash: delta)
    func row(_ samples: [TrialSample]) -> StudioRow {
        StudioRow(job: JobSpec(stage: .pilot, index: 0, trial: trial),
            result: TrialResult(trial: trial, samples: samples), setupSeconds: 1, thermal: "nominal",
            power: "AC", lowPower: false, provider: settings)
    }
    try SplashSample.validate(row([sample]), after: [])
    #expect(SplashTiming.total([sample]) == nil)
    var start = try nativeSnapshot(1), end = try nativeSnapshot(2)
    start.metrics.prefill_wall_ms = 420
    start.metrics.decode_wall_ms = 180
    end.metrics.prefill_wall_ms = 670
    end.metrics.decode_wall_ms = 680
    var timed = sample
    timed.splash = try end.splashDelta(from: start, trial: trial, actions: [])
    let roundTrip = try JSONDecoder().decode(TrialSample.self, from: JSONEncoder().encode(timed))
    let total = try #require(SplashTiming.total([roundTrip, timed]))
    #expect(total.prefill == 0.5 && total.decode == 1)
    #expect(SplashTiming.total([roundTrip, sample]) == nil)
    end.metrics.decode_wall_ms = 80
    #expect(try end.splashDelta(from: start, trial: trial, actions: []).timing == nil)
    end.metrics.decode_wall_ms = nil
    #expect(SplashTiming.since(start.metrics, end.metrics) == nil)
    timed.splash?.timing = SplashTiming(prefill: 0, decode: -1)
    #expect(throws: AppFailure.self) { try SplashSample.validate(row([timed]), after: []) }
    #expect(throws: AppFailure.self) { try SplashSample.validate(row([sample]), after: [row([sample])]) }
    #expect(throws: AppFailure.self) { try SplashSample.validate(row([sample, sample]), after: []) }
    var altered = sample
    altered.draftAcceptance = 1
    #expect(throws: AppFailure.self) { try SplashSample.validate(row([altered]), after: []) }
    altered.splash = nil
    #expect(throws: AppFailure.self) { try SplashSample.validate(row([altered]), after: []) }
}

@Test func calibrationDoesNotUpgradeOldDecisionsOrAdjacentWeights() throws {
    var settings = TunePreferences()
    settings.completion = 40
    settings.quality = 40
    settings.firstText = 20
    #expect(TuneCalibration.supports(settings))
    #expect(!TuneCalibration.supports(settings, calibration: TuneCalibration.original))
    settings.completion = 41
    #expect(!TuneCalibration.supports(settings))
    settings.completion = 40
    settings.lossPoints = 1
    #expect(!TuneCalibration.supports(settings))
    settings.lossPoints = 0
    settings.alternateRoute = .finite
    #expect(!TuneCalibration.supports(settings))
}
