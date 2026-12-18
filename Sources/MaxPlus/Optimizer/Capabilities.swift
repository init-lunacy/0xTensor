import Foundation

struct ModelInventory: Codable, Equatable, Sendable {
    let architecture: String
    let layers, experts: Int?
    let visionDeclared: Bool
    let bits: [Int]
    let weightBytes: UInt64
    let shards: Int
    let workingSet: UInt64
    var precision: String {
        bits.isEmpty ? "Native format" : bits.map(String.init).joined(separator: "/") + " bit"
    }
    static func read(_ source: StudioSource, root: URL, workingSet: UInt64) throws -> Self {
        let target = source.asset?.target ?? source.weights.directory(root)
        if source.asset?.gguf == true {
            guard let bytes = try target.resourceValues(forKeys: [.fileSizeKey]).fileSize, bytes > 24
            else { throw AppFailure("Missing GGUF file.") }
            return .init(
                architecture: source.asset?.family ?? "GGUF", layers: nil, experts: nil,
                visionDeclared: false, bits: [], weightBytes: UInt64(bytes), shards: 1,
                workingSet: workingSet)
        }
        let config = target.appending(path: "config.json")
        guard let size = try config.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 16 << 20,
            let info = try JSONSerialization.jsonObject(with: Data(contentsOf: config)) as? [String: Any]
        else { throw AppFailure("Invalid model configuration.") }
        let text = info["text_config"] as? [String: Any] ?? info
        let quant =
            info["quantization"] as? [String: Any] ?? info["quantization_config"] as? [String: Any]
            ?? [:]
        var precision = Set(quant.values.compactMap { ($0 as? [String: Any])?["bits"] as? Int })
        if let n = quant["bits"] as? Int { precision.insert(n) }
        let files = try FileManager.default.contentsOfDirectory(
            at: target, includingPropertiesForKeys: [.fileSizeKey]
        ).filter { $0.pathExtension == "safetensors" }
        let bytes = try files.reduce(UInt64(0)) { sum, file in
            sum + UInt64(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        }
        guard bytes > 0 else { throw AppFailure("No local weight shards.") }
        let name = info["model_type"] as? String ?? source.asset?.family ?? "MLX"
        let safe = name.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-.")).contains($0)
        }
        return .init(
            architecture: safe ? String(name.prefix(64)) : "MLX",
            layers: text["num_hidden_layers"] as? Int,
            experts: text["num_experts"] as? Int,
            visionDeclared: info["vision_config"] != nil && info["language_model_only"] as? Bool != true,
            bits: precision.filter { (1...32).contains($0) }.sorted(), weightBytes: bytes,
            shards: files.count, workingSet: workingSet)
    }
}
