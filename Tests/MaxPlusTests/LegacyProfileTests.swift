import Foundation
import Testing

@testable import MaxPlus

@Test func discoveryRejectsInvalidRecipesAndKeepsLegacyKeys() throws {
    #expect(!DiscoveryRecipe(selector: 101).valid)
    #expect(!DiscoveryRecipe(gpu: 10).valid)
    #expect(!ProjectionMix(high: 22, strength: 90, family: .attention).valid)
    #expect(Profile().key == "focus-tuned-int8")
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    #expect(throws: (any Error).self) { try DiscoveryRecipe(selector: 50).verify(in: root) }
}

@Test func importedDeploymentRejectsUnsafePathsAndUnsupportedLegacyParameters() throws {
    let bad = ModelAsset(id: "../bad", family: "Bad", gguf: true, splash: false, nvfp4: false, recurrent: false)
    #expect(!bad.valid)
    var profile = Profile(routing: .apex)
    var deployment = Deployment(source: .imported(bad), backend: .llama)
    #expect(throws: AppFailure.self) { try deployment.validate(profile) }
    let asset = ModelAsset(id: String(repeating: "1", count: 64), family: "GGUF", gguf: true,
                           splash: false, nvfp4: false, recurrent: false)
    deployment = Deployment(source: .imported(asset), backend: .llama)
    profile.deployment = deployment
    try deployment.validate(profile)
    deployment.threads = 128
    #expect(throws: AppFailure.self) { try deployment.validate(profile) }
    deployment.threads = 4
    profile.discovery = DiscoveryRecipe(selector: 25)
    #expect(throws: AppFailure.self) { try deployment.validate(profile) }
    profile.discovery = nil
    profile.compactKV = true
    #expect(throws: AppFailure.self) { try deployment.validate(profile) }
    profile.compactKV = false
    deployment.compressed = true
    #expect(throws: AppFailure.self) { try deployment.validate(profile) }
    deployment.compressed = false
    deployment.fp32 = true
    #expect(throws: AppFailure.self) { try deployment.validate(profile) }
    deployment.fp32 = false
    profile.discovery = DiscoveryRecipe(target: ProjectionMix(high: 15, strength: 70, family: .all))
    #expect(throws: AppFailure.self) { try deployment.validate(profile) }
}

@Test func importedBackendCompatibilityPreservesLegacyCapabilityConstraints() throws {
    let asset = ModelAsset(id: String(repeating: "1", count: 64), family: "example", gguf: true,
                           splash: true, nvfp4: false, recurrent: false)
    let source = StudioSource.imported(asset)
    #expect(!StudioBackend.mlxLM.adapter.accepts(source))
    for backend in [StudioBackend.tuned, .stock, .llama] {
        #expect(backend.adapter.accepts(source))
        var profile = Profile(runtime: backend == .stock ? .stock : .tuned, routing: .apex)
        let deployment = Deployment(source: source, backend: backend)
        profile.deployment = deployment
        try deployment.validate(profile)
        #expect(profile.discovery?.target == nil)
        profile.compactKV = true
        #expect(throws: AppFailure.self) { try deployment.validate(profile) }
    }
    #expect(!StudioBackend.llama.adapter.accepts(.installed(.focus)))
    #expect(Profile().key == "focus-tuned-int8")
}

@Test func actualInventoryInspectsLocalModel() throws {
    guard let path = ProcessInfo.processInfo.environment["MAXPLUS_DISCOVERY_ROOT"] else { return }
    let model = try ModelInventory.read(.installed(.focus), root: URL(filePath: path), workingSet: 0)
    #expect(
        model.weightBytes > 1 << 30 && model.shards > 1 && model.bits.count >= 2 && model.visionDeclared)
}

@Test func legacyPrefillAndMicrobatchOverridesKeepLaunchAndProfileIdentity() throws {
    let asset = ModelAsset(id: String(repeating: "a", count: 64), family: "MLX-LM", gguf: false,
                           splash: false, nvfp4: false, recurrent: false)
    var base = Profile(routing: .apex)
    base.deployment = Deployment(source: .imported(asset), backend: .mlxLM)
    var expanded = base
    expanded.deployment?.prefill = 512
    #expect(base != expanded)
    #expect(!base.key.contains("prefill"))
    #expect(Array(try expanded.guardianArguments(at: .temporaryDirectory).suffix(2)) == ["prefill-v1", "512"])
    expanded.deployment?.prefill = 1024
    #expect(throws: (any Error).self) { try expanded.guardianArguments(at: .temporaryDirectory) }
    var splash = Profile(routing: .apex)
    splash.deployment = Deployment(source: .installed(.focus), backend: .tuned)
    var half = splash
    half.deployment?.allowance = 50
    #expect(splash != half && splash.key != half.key)
    var wide = splash
    wide.deployment?.wideKV = true
    #expect(splash != wide)
    #expect(try wide.guardianArguments(at: .temporaryDirectory)[3] == "bf16")
    wide.deployment?.allowance = 51
    #expect(throws: AppFailure.self) { try wide.deployment?.validate(wide) }
    let gguf = ModelAsset(id: String(repeating: "b", count: 64), family: "GGUF", gguf: true,
                         splash: false, nvfp4: false, recurrent: false)
    var llama = Profile(routing: .apex)
    llama.deployment = Deployment(source: .imported(gguf), backend: .llama)
    llama.deployment?.microbatch = 64
    #expect(try llama.guardianArguments(at: .temporaryDirectory).last == "64")
}
