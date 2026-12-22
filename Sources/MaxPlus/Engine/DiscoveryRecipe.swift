import CryptoKit
import Foundation

/// Recipes are values. Only the local builder and launcher resolve them into paths.
struct ProjectionMix: Codable, Hashable, Sendable {
    enum Family: String, Codable, Sendable {
        case all, attention, expert
        var size: Int { self == .all ? 44 : 22 }
    }
    let high: Int
    let strength: Int
    let family: Family
    var valid: Bool { (1..<family.size).contains(high) && (25...125).contains(strength) }
    var name: String { "Mix-v1-\(high)-\(strength)-\(family.rawValue)" }
    var label: String {
        "\(family.rawValue.capitalized) · \(strength)% LoRA · \(high)/\(family.size) at 8-bit"
    }
}

struct DiscoveryRecipe: Codable, Hashable, Sendable {
    var target: ProjectionMix?
    var selector = 0
    var verifyAll = false
    var gpu = 100
    var valid: Bool {
        (target?.valid ?? true) && (-100...100).contains(selector) && [90, 100].contains(gpu)
    }
    var needsBuild: Bool { target != nil || selector != 0 }
    var key: String {
        "\(target?.name ?? "focus")-d\(selector)-\(verifyAll ? "all" : "auto")-g\(gpu)"
    }
    var label: String {
        (selector == 0 ? "Original draft" : "Selector \(selector)%")
            + " · \(verifyAll ? "all rows" : "auto rows") · GPU \(gpu)%"
    }
    var buildArguments: [String] {
        [
            String(target?.high ?? 0), String(target?.strength ?? 0),
            target?.family.rawValue ?? "none", String(selector),
        ]
    }
    var launchArguments: [String] { [String(selector), verifyAll ? "all" : "auto", String(gpu)] }
    static var storage: URL {
        URL.applicationSupportDirectory.appending(path: "Heretic Max Plus/Models")
    }

    /// Check the edited weights and metadata on each launch. The builder also verifies every base shard.
    func verify(in storage: URL = Self.storage) throws {
        let failure = AppFailure(
            "The saved model files are missing or changed. Restore the originals or choose another model in the Library.")
        guard valid else { throw failure }
        func read(_ folder: URL, _ name: String) throws -> Data {
            let file = folder.appending(path: name)
            guard file.resolvingSymlinksInPath().path == file.path,
                try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
            else { throw failure }
            return try Data(contentsOf: file, options: .mappedIfSafe)
        }
        func check(_ folder: URL, _ name: String, _ digest: String?) throws {
            let actual = SHA256.hash(data: try read(folder, name)).map { String(format: "%02x", $0) }
                .joined()
            guard actual == digest else { throw failure }
        }
        if let target {
            struct Manifest: Decodable {
                let recipe: String
                let hashes: [String: String]
                enum CodingKeys: String, CodingKey {
                    case recipe
                    case hashes = "files_sha256"
                }
            }
            let folder = storage.appending(path: target.name)
            let manifest = try JSONDecoder().decode(
                Manifest.self, from: read(folder, "calibration.json"))
            guard manifest.recipe == target.name else { throw failure }
            for name in ["config.json", "model.safetensors.index.json", "heretic.safetensors"] {
                try check(folder, name, manifest.hashes[name])
            }
        }
        if selector != 0 {
            struct Manifest: Decodable {
                let amount: Int
                let digest: String
            }
            let folder = storage.appending(path: "Selector-v1-\(selector)")
            let manifest = try JSONDecoder().decode(Manifest.self, from: read(folder, "selector.json"))
            guard manifest.amount == selector else { throw failure }
            try check(folder, "model.safetensors", manifest.digest)
            try check(
                folder, "config.json", "62812584d0cb5a1824a8141d7996cd546a97df952fe785a8e6e0c07e96a0801f"
            )
        }
    }
}
