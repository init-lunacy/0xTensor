import Foundation

struct ModelAsset: Codable, Hashable, Sendable, Identifiable {
    let id, family: String
    let gguf, splash, nvfp4, recurrent: Bool
    var nativeMLX: Bool { family == "MLX-LM" && !gguf && !splash && !nvfp4 && !recurrent }
    var valid: Bool {
        StudioFiles.isDigest(id)
            && !family.isEmpty && family.count < 100 && (gguf || splash || nativeMLX)
    }
    var directory: URL { StudioFiles.models.appending(path: id) }
    var target: URL { directory.appending(path: gguf ? "model.gguf" : "target") }
    var draft: URL { directory.appending(path: "draft") }
    private struct Manifest: Decodable {
        struct File: Decodable {
            let bytes: UInt64
            let sha: String
        }
        let family: String
        let gguf, splash, nvfp4, recurrent: Bool
        let files: [String: File]
    }
    static func load(_ folder: URL, thorough: Bool = false, expectedGGUF: HubFile? = nil) throws -> Self {
        let failure = AppFailure(
            "Imported checkpoint changed or is incomplete. Reimport a verified copy.")
        let file = folder.appending(path: "asset.json")
        guard file.path == file.resolvingSymlinksInPath().path else { throw failure }
        let data = try StudioFiles.readDocument(file, limit: (4 << 20) - 1)
        guard StudioFiles.digest(data) == folder.lastPathComponent else {
            throw failure
        }
        let m = try JSONDecoder().decode(Manifest.self, from: data)
        if let expectedGGUF {
            guard m.gguf, m.files.count == 1, let record = m.files["model.gguf"],
                record.bytes == expectedGGUF.bytes, record.sha == expectedGGUF.sha256?.lowercased()
            else { throw HubError.integrity }
        }
        let result = Self(
            id: folder.lastPathComponent, family: m.family, gguf: m.gguf, splash: m.splash,
            nvfp4: m.nvfp4, recurrent: m.recurrent)
        guard result.valid, !m.files.isEmpty,
            m.files[m.gguf ? "model.gguf" : "target/config.json"] != nil,
            !m.splash || m.files["draft/config.json"] != nil
        else { throw failure }
        for (name, record) in m.files {
            try Task.checkCancellation()
            let path = folder.appending(path: name)
            guard !name.contains(".."), !name.hasPrefix("/"),
                path.path == path.resolvingSymlinksInPath().path,
                path.path.hasPrefix(folder.path + "/"),
                try path.resourceValues(forKeys: [.fileSizeKey]).fileSize == Int(exactly: record.bytes)
            else { throw failure }
            if thorough || name.hasSuffix(".json") {
                guard
                    StudioFiles.digest(try Data(contentsOf: path, options: .mappedIfSafe)) == record.sha
                else { throw failure }
            }
        }
        return result
    }
}

enum StudioSource: Codable, Hashable, Sendable, Identifiable {
    case installed(Weights)
    case imported(ModelAsset)
    var id: String {
        switch self {
        case .installed(let w): w.rawValue
        case .imported(let a): a.id
        }
    }
    var title: String {
        switch self {
        case .installed(let w): w.label
        case .imported(let a): a.family + " · " + String(a.id.prefix(8))
        }
    }
    var asset: ModelAsset? {
        if case .imported(let a) = self { return a }
        return nil
    }
    var weights: Weights {
        if case .installed(let w) = self { return w }
        return .focus
    }
    var edits: Bool { asset == nil && [.focus, .imprint].contains(weights) }
    var valid: Bool { asset?.valid ?? true }
}
