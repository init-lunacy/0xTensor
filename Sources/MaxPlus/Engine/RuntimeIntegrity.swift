import CryptoKit
import Foundation

/// Startup, repair, model import and saved reply checks must agree on the service payload.
enum RuntimeIntegrity {
    static func backend(at root: URL) -> String {
        LocalInstallation.managed(root) ? "ManagedBackend" : "Backend"
    }

    /// Select a single complete, signed manifest. Never accept a mix of releases.
    static func manifest(at root: URL) -> String {
        let primary = backend(at: root)
        guard primary == "ManagedBackend",
              let server = try? Data(contentsOf: root.appending(path: "app/server.py"))
        else { return primary }
        let digest = StudioFiles.digest(server)
        for name in ["ManagedBackendPreAdmission", "ManagedBackendV4", "ManagedBackendAdmission"] {
            if let file = Bundle.main.url(forResource: name, withExtension: "json"),
               let bytes = try? Data(contentsOf: file),
               let pins = try? JSONDecoder().decode([String: String].self, from: bytes),
               pins["app/server.py"] == digest,
               let page = try? Data(contentsOf: root.appending(path: "app/chat.html")),
               pins["app/chat.html"] == StudioFiles.digest(page) { return name }
        }
        return primary
    }

    static func verify(_ root: URL, stock: Bool = false, studio: Bool = true) throws {
        try check(root, resource: manifest(at: root))
        if studio { try check(root, resource: "StudioRuntime") }
        if stock {
            let folder = RuntimeChoice.stock.directory(root)
            try check(folder, resource: "Stock")
            if studio { try check(folder, resource: "StudioStock") }
        }
    }

    /// Verify the launcher's matching router and client before draining the
    /// old engine. Installation verification covers the runtime separately.
    static func verifyRouter() throws {
        guard let resources = Bundle.main.resourceURL else { throw AppFailure("Missing router resources.") }
        try check(resources, resource: "RouterAdmission")
    }

    /// Identity for the last text check only. This never grants permission to launch.
    static func evidenceID(_ root: URL, backend: StudioBackend) -> String? {
        guard let resources = Bundle.main.resourceURL else { return nil }
        var files = [manifest(at: root) + ".json", "RouterAdmission.json"]
        switch backend {
        case .stock: files.append("Stock.json")
        case .tuned: break
        case .mlxLM: files += ["Distribution/MLXLock.json", "MLXHost.py"]
        case .llama:
            guard LlamaBackend.bundled else { return nil }
            files += ["Llama.json", "LlamaHost.py"]
        }
        return try? StudioFiles.fingerprint(files.map {
            StudioFiles.digest(try Data(contentsOf: resources.appending(path: $0)))
        })
    }

    private static func check(_ root: URL, resource: String) throws {
        let managed = resource.hasPrefix("ManagedBackend")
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
