import Foundation
import Testing

@testable import MaxPlus

private func statusFixture(extended: Bool = true) throws -> EngineStats {
    let extra =
        extended
        ? """
        "memory_governor":{"limit_bytes":2147483648},
        "identity":{"kv":{"format":"int8"},"cache":{"activations":"bf16"}},
        """ : ""
    let data = Data(
        """
        {\(extra)
        "weights":{"released":false,"restoring":false},
        "memory_actual":{"current_bytes":1073741824,"peak_bytes":1610612736},
        "maximum_context_tokens":2048, "memory_pressure":"normal",
        "thermal_state":"nominal", "metrics":{"decode_tokens_per_second":42.5}}
        """.utf8)
    return try JSONDecoder().decode(EngineStats.self, from: data)
}

@Test func engineReadingsAreCurrentAndOlderProvidersCanOmitOptionalFields() throws {
    let old = EngineStatus(
        profile: Profile(), phase: .online, stats: try statusFixture(extended: false), owns: false)
    #expect(old.budget == nil && old.cache == nil && old.releasePolicy == nil)
    #expect(old.connection == "Existing web server")
    var stats = try statusFixture()
    stats.weights.idle_release_seconds = 75
    let current = EngineStatus(profile: Profile(), phase: .online, stats: stats, owns: true)
    #expect(current.model == "Max Plus")
    #expect(current.context == "\(2048.formatted()) tokens")
    #expect(current.memory == "1.00 GiB")
    #expect(current.peak == "1.50 GiB")
    #expect(current.budget == "2.00 GiB")
    #expect(current.cache == "INT8 KV · BF16 state")
    #expect(current.decode == "42.5 tok/s")
    #expect(current.releasePolicy != nil)
    stats.weights.released = true
    #expect(EngineStatus(profile: Profile(), phase: .online, stats: stats, owns: true).state == .idle)
    stats.weights.restoring = true
    #expect(
        EngineStatus(profile: Profile(), phase: .online, stats: stats, owns: true).state == .restoring)
}

@Test func staleReadingsNeverSurviveDisconnectOrProfileChanges() throws {
    let states: [(Engine.Phase, EngineStatus.State)] = [
        (.checking, .connecting), (.loading, .loading), (.stopped, .stopped),
        (.failed("example"), .failed),
    ]
    for (phase, state) in states {
        let snapshot = EngineStatus(
            profile: Profile(), phase: phase, stats: try statusFixture(), owns: false)
        #expect(snapshot.state == state)
        #expect(snapshot.stats == nil)
        #expect(snapshot.context == nil && snapshot.budget == nil && snapshot.cache == nil)
        #expect(snapshot.memory == nil && snapshot.peak == nil && snapshot.decode == nil)
    }
}

@Test func importedModelNamesAndLimitsFollowTheSelectedAsset() throws {
    let id = String(repeating: "b", count: 64)
    for backend in [StudioBackend.llama, .mlxLM] {
        let asset = ModelAsset(
            id: id, family: backend == .llama ? "GGUF" : "MLX-LM",
            gguf: backend == .llama, splash: false, nvfp4: false, recurrent: false)
        var profile = Profile()
        profile.deployment = Deployment(source: .imported(asset), backend: backend)
        let package = ModelPackage(
            model: HubModel(id: "example/local", revision: nil),
            format: backend == .llama ? .gguf : .nativeMLX, files: [])
        let current = EngineStatus(
            profile: profile, phase: .online, stats: try statusFixture(), owns: true,
            receipts: [ModelReceipt(package: package, id: id)])
        #expect(current.model == "example/local")
        #expect(!profile.label.contains("Max Plus"))
        var routed = profile
        routed.routing = .apex
        #expect(routed.displayLabel(importedName: current.model) == "example/local · Apex")
        #expect(current.provider == (backend == .llama ? "llama.cpp · GGUF" : "MLX-LM · Metal"))
        #expect(current.cache == nil)
        #expect(current.context == "\(2048.formatted()) tokens")
        #expect(profile.contextLimit == "Up to 8K · Text")
        let fallback = EngineStatus(
            profile: profile, phase: .stopped, stats: nil, owns: false,
            receipts: [ModelReceipt(package: package, id: "another")])
        #expect(fallback.model == StudioSource.imported(asset).title)
    }
}
