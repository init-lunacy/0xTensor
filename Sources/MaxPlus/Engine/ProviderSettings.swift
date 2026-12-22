import Foundation

/// Provider measurements come from the running worker, independently of the router.
struct ProviderSettings: Codable, Sendable {
    let provider, verification, prefix_cache_policy: String
    var threads, threads_batch, prefill_step_size: Int?

    var splash: SplashSettings?
}

/// Native /status evidence, independent of the launch arguments.
struct SplashSettings: Codable, Equatable, Sendable {
    let instance, target, layout, build: String
    let format, verification: String
    let gpu: Int
    let persistent: Bool
    let diskLimit: Int
}
