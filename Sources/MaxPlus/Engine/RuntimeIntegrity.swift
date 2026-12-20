import CryptoKit
import Foundation

/// Startup, repair, model import and experiment fingerprints must agree on the service payload.
enum RuntimeIntegrity {
    static func backend(at root: URL) -> String {
        LocalInstallation.managed(root) ? "ManagedBackend" : "Backend"
    }

    static func verify(_ root: URL, stock: Bool = false, studio: Bool = true) throws {
        try check(root, resource: backend(at: root))
        if studio { try check(root, resource: "StudioRuntime") }
        if stock {
            let folder = RuntimeChoice.stock.directory(root)
            try check(folder, resource: "Stock")
            if studio { try check(folder, resource: "StudioStock") }
        }
    }

    private static func check(_ root: URL, resource: String) throws {
        let managed = resource == "ManagedBackend"
        guard let manifest = Bundle.main.url(forResource: resource, withExtension: "json") else {
            throw AppFailure("Rebuild Max Plus to restore its integrity manifest.")
        }
        let names = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: manifest))
        for (name, expected) in names {
            let file = root.appending(path: name)
            guard FileManager.default.fileExists(atPath: file.path) else {
                throw AppFailure(
                    managed
                        ? "A managed component is missing. Use Update or repair to restore the runtime."
                        : "A required engine file is missing. Restore the selected installation.")
            }
            let actual = SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map {
                String(format: "%02x", $0)
            }.joined()
            guard actual == expected else {
                throw AppFailure(
                    "The backend changed (\(name)). Verify the installation before rebuilding this app.")
            }
        }
    }
}
