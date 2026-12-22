import Foundation
import Testing
@testable import MaxPlus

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


@Test func nativeProviderSettingsRequireCompleteCurrentWorkerEvidence() throws {
    let status = try #require(try nativeSnapshot(1).effectiveProvider)
    #expect(status.provider == "splash" && status.verification == "native-status")
    #expect(status.prefix_cache_policy == "fresh-process")
    let splash = try #require(status.splash)
    #expect(splash.instance == "fresh" && splash.gpu == 100 && splash.verification == "auto")
    #expect(splash.format == "int8" && !splash.persistent && splash.diskLimit == 1073741824)
    #expect(splash.target == String(repeating: "c", count: 64))
    #expect(splash.layout == splash.target && splash.build == "native")
    #expect(try nativeSnapshot(1, gpu: 90).effectiveProvider?.splash?.gpu == 90)
    #expect(try nativeSnapshot(1, verification: "all").effectiveProvider?.splash?.verification == "all")
    #expect(try nativeSnapshot(1, persistent: true).effectiveProvider?.prefix_cache_policy == "persistent")
    var missing = try nativeSnapshot(1)
    missing.identity = nil
    #expect(missing.effectiveProvider == nil)
    missing.provider_settings = status
    #expect(missing.effectiveProvider == nil)
    missing = try nativeSnapshot(1)
    missing.weights.released = true
    #expect(missing.effectiveProvider == nil)
    missing.weights.released = false
    missing.weights.restoring = true
    #expect(missing.effectiveProvider == nil)
}

@Test func ordinaryGuardianArgumentsRemainCompatibleWithLegacySelections() throws {
    let root = URL(filePath: "/mock/Max Plus")
    #expect(try Profile().guardianArguments(at: root) == ["Start Heretic Max Plus.command"])
    #expect(try Profile().guardianArguments(at: root, proof: true).first == "--profile")
    var edited = Profile()
    edited.discovery = DiscoveryRecipe(verifyAll: true)
    #expect(try edited.guardianArguments(at: root, proof: true).suffix(3) == ["0", "all", "100"])
}
