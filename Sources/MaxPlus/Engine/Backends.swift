import Foundation

enum StudioBackend: String, Codable, CaseIterable, Sendable {
    case tuned, stock, llama, mlxLM
    var label: String {
        switch self {
        case .tuned: "Splash · M4"
        case .stock: "Splash · Stock"
        case .llama: "llama.cpp · Metal"
        case .mlxLM: "MLX-LM · Metal"
        }
    }
    var adapter: any BackendAdapter {
        switch self {
        case .tuned, .stock: SplashBackend(id: self)
        case .llama: LlamaBackend()
        case .mlxLM: MLXTextBackend()
        }
    }
}

/// All executable choices are compiled into the app. Data imports never supply launchers.
protocol BackendAdapter: Sendable {
    var id: StudioBackend { get }
    func accepts(_ source: StudioSource) -> Bool
    func arguments(_ profile: Profile, _ deployment: Deployment, _ root: URL) throws -> [String]
}

struct SplashBackend: BackendAdapter {
    let id: StudioBackend
    func accepts(_ source: StudioSource) -> Bool { source.valid && (source.asset?.splash ?? true) }
    func arguments(_ p: Profile, _ d: Deployment, _ root: URL) throws -> [String] {
        let r = p.discovery ?? DiscoveryRecipe()
        let draft = d.source.asset?.draft.path ?? "-"
        let state = (d.source.asset?.recurrent ?? true) ? (d.fp32 ? "fp32" : "bf16") : "none"
        return [
            p.directory(root).path, p.runtime.rawValue,
            p.compactKV ? "nvfp4" : (d.wideKV == true ? "bf16" : "int8"),
            p.weights == .adapter ? "yes" : "no", p.key, p.routing.rawValue,
        ] + r.launchArguments + [draft, state, d.compressed ? "int8" : "exact", "0", "0", "off"]
    }
}

struct MLXTextBackend: BackendAdapter {
    let id = StudioBackend.mlxLM
    func accepts(_ source: StudioSource) -> Bool { source.valid && source.asset?.nativeMLX == true }
    func arguments(_ p: Profile, _ d: Deployment, _ root: URL) throws -> [String] {
        guard let asset = d.source.asset, asset.nativeMLX else { throw AppFailure("Choose an MLX-LM text model.") }
        return [asset.target.path, "mlx", "int8", "no", p.key, p.routing.rawValue, "0", "auto", "100", "-", "none", "exact"]
            + (d.prefill.map { ["prefill-v1", String($0)] } ?? [])
    }
}

struct LlamaBackend: BackendAdapter {
    let id = StudioBackend.llama
    static let dockerBinary =
        "/Applications/Docker.app/Contents/Resources/model-runner/bin/com.docker.llama-server"
    static var bundled: Bool {
        Bundle.main.object(forInfoDictionaryKey: "StudioLlamaBundled") as? Bool == true
    }
    static var binary: String {
        if bundled {
            return Bundle.main.bundleURL.appending(path: "Contents/Frameworks/llama/llama-server").path
        }
        return dockerBinary
    }
    /// The outer application signature seals the manifest; every inner component is pinned after signing.
    static func verifyComponents(folder: URL, manifest: URL) throws {
        let manager = FileManager.default
        let metadata = try folder.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        guard metadata.isSymbolicLink != true, metadata.isDirectory == true else {
            throw AppFailure("Bundled llama.cpp is unavailable.")
        }
        let pins = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: manifest))
        let files = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        guard !pins.isEmpty, pins["llama-server"] != nil,
            Set(files.map(\.lastPathComponent)) == Set(pins.keys) else {
            throw AppFailure("Bundled llama.cpp inventory changed.")
        }
        for (name, pin) in pins {
            guard !name.isEmpty, name != ".", name != "..", !name.contains("/"),
                pin.count == 64, pin.allSatisfy({ $0.isHexDigit }) else {
                throw AppFailure("Invalid llama.cpp manifest.")
            }
            let file = folder.appending(path: name)
            let values = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
            guard values.isSymbolicLink != true, values.isRegularFile == true,
                StudioFiles.digest(try Data(contentsOf: file, options: .mappedIfSafe)) == pin else {
                throw AppFailure("Bundled llama.cpp component changed.")
            }
        }
        guard manager.isExecutableFile(atPath: folder.appending(path: "llama-server").path) else {
            throw AppFailure("Bundled llama.cpp is not executable.")
        }
    }
    func accepts(_ source: StudioSource) -> Bool { source.valid && source.asset?.gguf == true }
    func arguments(_ p: Profile, _ d: Deployment, _ root: URL) throws -> [String] {
        guard let file = d.source.asset?.target else { throw AppFailure("Select a local GGUF model.") }
        return [
            file.path, "llama", "int8", "no", p.key, p.routing.rawValue, "0", "auto", "100", "-", "none",
            "exact",
            String(d.threads), String(d.batch), d.flash ? "on" : "off", String(d.microbatch ?? d.batch),
        ]
    }
}

struct Deployment: Codable, Hashable, Sendable {
    let source: StudioSource
    let backend: StudioBackend
    var fp32 = false, compressed = false
    var concise: Bool?
    var wideKV: Bool?
    var allowance: Int?
    var microbatch: Int?
    var prefill: Int?
    private var overrides: String {
        var result = wideKV == true ? "-bf16" : ""
        if let allowance { result += "-r" + String(allowance) }
        if let prefill { result += "-prefill" + String(prefill) }
        if let microbatch { result += "-u" + String(microbatch) }
        return result
    }
    var threads = 4, batch = 512, flash = true
    var key: String {
        "v2-\(source.id)-\(backend.rawValue)-\(fp32 ? 32:16)-\(compressed ? 8:16)-t\(threads)-b\(batch)-f\(flash ? 1:0)"
            + (concise == true ? "-brief" : "") + overrides
    }
    var details: String {
        if backend == .mlxLM { return "MLX-LM · Metal · Text · prefill \(prefill ?? 256)" }
        if backend == .llama {
            return
                "\(backend.label) · \(threads) threads · batch \(batch) · micro \(microbatch ?? batch) · flash \(flash ? "on":"off")"
        }
        return backend.label + (allowance.map { " · \($0)% reasoning" } ?? "")
            + (concise == true ? " · Concise" : "")
            + ((source.asset?.recurrent ?? true)
                ? " · \(fp32 ? "FP32":"BF16") · \(compressed ? "INT8 states":"exact states")" : "")
    }
    func validate(_ profile: Profile) throws {
        let splash = backend == .tuned || backend == .stock
        let configurableKV = splash && (source.asset?.nvfp4 ?? true)
        let recurrent = splash && (source.asset?.recurrent ?? true)
        guard backend.adapter.accepts(source), profile.weights == source.weights,
            profile.runtime == (backend == .stock ? RuntimeChoice.stock : .tuned),
            profile.routing != .standard, profile.discovery?.valid != false,
            !profile.compactKV || configurableKV,
            wideKV == nil || (wideKV == true && !profile.compactKV && configurableKV),
            allowance == nil || (backend != .llama && (allowance == 50 || allowance == 150)),
            prefill == nil || (backend == .mlxLM && [128, 512].contains(prefill)),
            microbatch == nil || (backend == .llama && microbatch == 64),
            !fp32 || recurrent, !compressed || recurrent,
            profile.discovery?.target == nil || (splash && source.edits),
            (profile.discovery?.selector ?? 0) == 0 || (splash && source.asset == nil),
            backend != .llama || (profile.discovery == nil && concise == nil),
            backend != .mlxLM || (profile.discovery == nil && concise == nil && allowance == nil),
            [2, 4, 6, 8].contains(threads), [128, 256, 512].contains(batch),
            backend == .llama || (threads == 4 && batch == 512 && flash)
        else { throw AppFailure("This model and backend do not support the selected parameters.") }
    }
    func verify(_ p: Profile, root: URL, thorough: Bool = false) throws {
        try validate(p)
        if let a = source.asset {
            guard try ModelAsset.load(a.directory, thorough: thorough) == a else {
                throw AppFailure("Model manifest mismatch.")
            }
        } else if !source.weights.available(root) {
            throw AppFailure("The selected checkpoint is missing.")
        }
        if backend == .llama {
            try verifyLlama()
        }
    }
    func verifyLlama() throws {
        if LlamaBackend.bundled {
            guard let resources = Bundle.main.resourceURL else {
                throw AppFailure("Missing llama.cpp resources.")
            }
            try LlamaBackend.verifyComponents(
                folder: Bundle.main.bundleURL.appending(path: "Contents/Frameworks/llama"),
                manifest: resources.appending(path: "Llama.json"))
            return
        }
        guard let pin = Bundle.main.object(forInfoDictionaryKey: "StudioLlamaSHA") as? String,
            !pin.isEmpty,
            StudioFiles.digest(
                try Data(contentsOf: URL(filePath: LlamaBackend.binary), options: .mappedIfSafe)) == pin
        else { throw AppFailure("The local llama.cpp installation is unavailable or changed.") }
    }
}
