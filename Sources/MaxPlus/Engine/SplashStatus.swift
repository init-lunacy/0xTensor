import Foundation

extension EngineStats {
    struct Instance: Decodable { let id: String? }
    struct GPU: Decodable { let percent: Int? }
    struct Disk: Decodable { let persistent: Bool?; let limit_bytes: Int? }
    struct Requests: Decodable { let submitted, completed: Int? }
    struct Reuse: Decodable { let prompt_tokens, reused_tokens: Int? }
    struct Scheduler: Decodable { let decode_batches: Int? }

    var effectiveProvider: ProviderSettings? {
        if let provider_settings { return provider_settings.splash == nil ? provider_settings : nil }
        guard !weights.released, !weights.restoring, maximum_context_tokens == 65536,
              let id = instance?.id, let target = identity?.kv?.target_model_sha256,
              let layout = identity?.cache?.loaded_model_layout_sha256, let build = identity?.cache?.build_id,
              identity?.cache?.cached_states == "exact", identity?.cache?.activations == "bf16",
              let format = identity?.kv?.format, let rows = verify_rows, let gpu = gpu_share?.percent,
              let persistent = disk?.persistent, let limit = disk?.limit_bytes else { return nil }
        let settings = SplashSettings(instance: id, target: target, layout: layout, build: build,
            format: format, verification: rows, gpu: gpu, persistent: persistent, diskLimit: limit)
        return ProviderSettings(provider: "splash", verification: "native-status",
            prefix_cache_policy: persistent ? "persistent" : "fresh-process", splash: settings)
    }
}
