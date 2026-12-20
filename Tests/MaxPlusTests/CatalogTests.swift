import Foundation
import Testing

@testable import MaxPlus

private let sampleModel = HubModel(id: "sample/chat", revision: String(repeating: "a", count: 40))
private func weight(_ path: String, size: Int64 = 1 << 30) -> HubFile {
    .init(path: path, bytes: size, sha256: String(repeating: "b", count: 64))
}

@Test func catalogRejectsAuxiliaryFilesAndAmbiguousVariants() {
    let detail = HubDetail(
        model: sampleModel,
        files: [
            weight("model.gguf"), weight("mmproj-F16.gguf"), weight("model-00001-of-00002.gguf"),
            weight("adapter.gguf"), weight("../outside.gguf"),
        ], card: "")
    #expect(ModelPackage.variants(detail).map(\.name) == ["model.gguf"])
    let bad = ModelPackage(
        model: sampleModel, format: .gguf, files: [weight("a.gguf"), weight("b.gguf")])
    #expect(!bad.valid)
    let gated = HubDetail(
        model: HubModel(id: "sample/private", gated: true), files: [weight("data.gguf")], card: "")
    #expect(ModelPackage.variants(gated).isEmpty)
}

@Test func catalogRespectsDiskMetalThermalsAndAdapterAvailability() {
    let variant = ModelPackage(
        model: sampleModel, format: .gguf, files: [weight("text.gguf", size: 4 << 30)])
    func fit(
        memory: Int64 = 32, metal: Int64 = 24, free: Int64 = 50, llama: Bool = true, hot: Bool = false
    ) -> ModelFit.Level {
        ModelFit.assess(
            variant,
            mac: .init(
                memory: memory << 30, metal: metal << 30, free: free << 30, llama: llama, hot: hot),
            coreNeeded: true
        ).level
    }
    #expect(fit() == .recommended)
    #expect(fit(metal: 4) == .unsupported)
    #expect(fit(memory: 6) == .unsupported)
    #expect(fit(free: 7) == .unsupported)
    #expect(fit(llama: false) == .unsupported)
    #expect(fit(hot: true) == .constrained)
}

@Test func nativeMLXHasIndependentAdmissionAndReplay() throws {
    var model = sampleModel
    model.tags = ["mlx"]
    let options = ModelPackage.variants(
        .init(
            model: model, files: [weight("config.json", size: 54), weight("model.safetensors")], card: ""
        ))
    #expect(Set(options.map(\.format)) == [.mlx, .nativeMLX])
    #expect(Set(options.map(\.id)).count == 2)
    let asset = ModelAsset(
        id: String(repeating: "d", count: 64), family: "MLX-LM", gguf: false,
        splash: false, nvfp4: false, recurrent: false)
    var search = StudioOptions.current
    search.source = .imported(asset)
    search.backends = [.mlxLM]
    search.axes = search.supported
    #expect(search.supported == [.routing])
    let space = try ParameterSpace(search)
    #expect(space.count == 4)
    for index in 0..<space.count {
        let p = try space.trial(index).profile
        #expect(p.nativeTextOnly && !p.allowsMedia)
        try p.deployment?.validate(p)
        #expect(try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(p)) == p)
    }
    search.backends = [.stock]
    #expect(throws: AppFailure.self) { try ParameterSpace(search) }
}
