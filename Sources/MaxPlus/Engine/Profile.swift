import Foundation

/// A profile selects only trusted local assets. No caller can inject a path or a shell fragment.
enum Weights: String, Codable, CaseIterable, Identifiable, Sendable {
    case focus, imprint, m4, apex32, adapter
    case q4g32, q4g64, q8g32, q8g64
    var id: Self { self }
    var displayName: String { self == .focus ? "Max Plus" : label }
    var label: String {
        switch self {
        case .focus: "Heretic Focus"
        case .imprint: "Swift Imprint"
        case .m4: "Heretic M4"
        case .apex32: "Heretic Apex 32"
        case .adapter: "Imprint + Heretic LoRA"
        default: "Calibrated \(bits)-bit · G\(group)"
        }
    }
    var detail: String {
        switch self {
        case .focus: "Max Plus default · 8-bit edits, groups of 64"
        case .imprint: "Original mixed-precision checkpoint"
        case .m4: "Compact merged Heretic edits"
        case .apex32: "8-bit edits, groups of 32"
        case .adapter: "Original checkpoint with runtime adapter"
        default: "Local build · 44 fitted projections"
        }
    }
    var custom: Bool { rawValue.hasPrefix("q") }
    var bits: Int { rawValue.hasPrefix("q4") ? 4 : 8 }
    var group: Int { rawValue.hasSuffix("32") ? 32 : 64 }
    func directory(_ root: URL) -> URL {
        let home = root.deletingLastPathComponent()
        switch self {
        case .focus: return home.appending(path: "Heretic Focus/models/Heretic-Focus")
        case .imprint, .adapter:
            return home.appending(path: "Swift Local/models/Swift-Qwen4-35B-A3B-MLX-Imprint")
        case .m4: return home.appending(path: "Heretic M4/models/Heretic-M4")
        case .apex32: return home.appending(path: "Heretic Apex 32/models/Heretic-Apex-32")
        default:
            return URL.applicationSupportDirectory.appending(
                path: "Heretic Max Plus/Models/Calibrated-\(bits)-\(group)")
        }
    }
    func available(_ root: URL) -> Bool {
        let folder = directory(root)
        let manager = FileManager.default
        return manager.isReadableFile(
            atPath: folder.appending(path: "model.safetensors.index.json").path)
            && manager.isReadableFile(atPath: folder.appending(path: "config.json").path)
            && (!custom
                || (manager.isReadableFile(atPath: folder.appending(path: "heretic.safetensors").path)
                    && manager.isReadableFile(atPath: folder.appending(path: "calibration.json").path)))
            && (self != .adapter
                || manager.isReadableFile(
                    atPath: root.deletingLastPathComponent().appending(
                        path: "Heretic Trial/adapter/adapter_model.safetensors"
                    ).path))
    }
}
enum RuntimeChoice: String, CaseIterable, Codable, Identifiable, Sendable {
    case tuned, stock
    var id: Self { self }
    var label: String { self == .tuned ? "M4 tuned" : "Stock Metal" }
    func directory(_ root: URL) -> URL {
        self == .tuned ? root : root.deletingLastPathComponent().appending(path: "Swift Local")
    }
}
enum Routing: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard, apex, greedy, finite, repair
    var id: Self { self }
    var label: String {
        switch self {
        case .standard: "Max Plus"
        case .apex: "Apex"
        case .greedy: "Apex · Greedy"
        case .finite: "Apex · Computation"
        case .repair: "Apex · Tool repair"
        }
    }
}
struct Profile: Hashable, Codable, Sendable {
    var weights: Weights = .focus
    var runtime: RuntimeChoice = .tuned
    var compactKV = false
    var discovery: DiscoveryRecipe?
    var deployment: Deployment?
    // Missing in 1.1 records. Keep the original profile identity and cache key.
    private(set) var policy: Routing?
    var routing: Routing {
        get { policy ?? .standard }
        set { policy = newValue == .standard ? nil : newValue }
    }
    init(
        weights: Weights = .focus, runtime: RuntimeChoice = .tuned, compactKV: Bool = false,
        routing: Routing = .standard
    ) {
        self.weights = weights
        self.runtime = runtime
        self.compactKV = compactKV
        self.policy = routing == .standard ? nil : routing
    }
    func directory(_ root: URL) -> URL {
        if let mix = discovery?.target { return DiscoveryRecipe.storage.appending(path: mix.name) }
        return deployment?.source.asset?.target ?? weights.directory(root)
    }
    var label: String {
        if let mix = discovery?.target { return mix.label + " · " + routing.label }
        if let deployment { return deployment.source.title + " · " + routing.label }
        return self == Profile()
            ? "Max Plus" : (routing == .standard ? weights.label : weights.label + " · " + routing.label)
    }
    var nativeTextOnly: Bool { deployment?.backend == .mlxLM }
    var allowsMedia: Bool { deployment?.backend != .llama && !nativeTextOnly }
    var serviceLabel: String {
        switch deployment?.backend {
        case .llama: "llama.cpp · GGUF"
        case .mlxLM: "MLX-LM · Metal"
        default: "Splash 1.8.2 · DFlash2"
        }
    }
    var engineLabel: String {
        if let deployment, deployment.backend == .llama || deployment.backend == .mlxLM { return deployment.details }
        return (deployment?.details ?? runtime.label)
            + (compactKV ? " · NVFP4" : (deployment?.wideKV == true ? " · BF16 KV" : " · INT8"))
            + (discovery.map { " · " + $0.label } ?? "")
    }
    var key: String {
        weights.rawValue + "-" + runtime.rawValue + (compactKV ? "-nvfp4" : "-int8")
            + (routing == .standard ? "" : "-" + routing.rawValue)
            + (discovery.map { "-" + $0.key } ?? "") + (deployment.map { "-" + $0.key } ?? "")
    }
    static var preferred: Profile {
        guard let data = UserDefaults.standard.data(forKey: "preferredProfile"),
            let saved = try? JSONDecoder().decode(Self.self, from: data)
        else { return Self() }
        return saved
    }
    func remember() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "preferredProfile")
    }
}
