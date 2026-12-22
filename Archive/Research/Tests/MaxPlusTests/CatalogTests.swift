import Foundation
import Testing
@testable import MaxPlus

private let sampleModel = HubModel(id: "sample/chat", revision: String(repeating: "a", count: 40))
private func weight(_ path: String, size: Int64 = 1 << 30) -> HubFile {
    .init(path: path, bytes: size, sha256: String(repeating: "b", count: 64))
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
