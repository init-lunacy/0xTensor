import Foundation

extension Profile {
    /// Validate the selected checkpoint independently of the guardian's process lifetime.
    /// Full imports are hashed once at admission. Repeated Studio trials reuse that preflight.
    func verifyModel(at root: URL, thorough: Bool = false) throws {
        try discovery?.verify()
        if let deployment {
            try deployment.verify(self, root: root, thorough: thorough)
            if deployment.source.asset != nil { return }
        }
        let draft = RuntimeChoice.stock.directory(root)
            .appending(path: "models/Qwen4-35B-A3B-DFlash2/model.safetensors")
        guard weights.available(root), discovery == nil || deployment != nil || weights == .focus,
            FileManager.default.isReadableFile(atPath: draft.path)
        else {
            throw AppFailure("Missing checkpoint or draft. Choose an installed model in the Library.")
        }
    }

    func guardianArguments(at root: URL, proof: Bool = false) throws -> [String] {
        if let deployment {
            try deployment.validate(self)
            return ["--profile"] + (try deployment.backend.adapter.arguments(self, deployment, root))
        }
        if !proof && self == Profile() { return ["Start Heretic Max Plus.command"] }
        return [
            "--profile", directory(root).path, runtime.rawValue, compactKV ? "nvfp4" : "int8",
            weights == .adapter ? "yes" : "no", key, routing.rawValue,
        ] + (discovery?.launchArguments ?? [])
    }

    func launchEnvironment(home: String) -> [String: String] {
        [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin", "HOME": home,
            "STUDIO_ALLOWANCE": String(deployment?.allowance ?? 100),
            "STUDIO_CONCISE": deployment?.concise == true ? "1" : "0",
            "STUDIO_IMPORTED": deployment?.source.asset == nil ? "0" : "1",
            "TMPDIR": NSTemporaryDirectory(), "LANG": "en_US.UTF-8", "USER": NSUserName(),
        ]
    }
}
