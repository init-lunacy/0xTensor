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
    var label: String { displayLabel(importedName: nil) }

    /// Standard routing historically has the same label as the starter model.
    /// Apply the route suffix only when there is an actual override.
    func displayLabel(importedName: String?) -> String {
        let name: String
        if let mix = discovery?.target {
            name = mix.label
        } else if let deployment {
            switch deployment.source {
            case .imported: name = importedName ?? deployment.source.title
            case .installed(let weights): name = weights.displayName
            }
        } else {
            name = self == Profile() ? "Max Plus" : weights.label
        }
        return routing == .standard ? name : name + " · " + routing.label
    }
    var nativeTextOnly: Bool { deployment?.backend == .mlxLM }
    var allowsMedia: Bool { deployment?.backend != .llama && !nativeTextOnly }
    var contextLimit: String {
        switch deployment?.backend {
        case .llama, .mlxLM: "Up to 8K · Text"
        case .tuned, .stock, nil: "Up to 64K"
        }
    }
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
    static var preferred: Profile { SelectionStore().selection.profile }
}

/// One atomic record owns profile and default effort, including interrupted switches.
struct ModelSelection: Codable, Equatable, Sendable {
    var profile: Profile
    var effort: Effort
}
struct SelectionRecord: Codable, Equatable, Sendable {
    struct Pending: Codable, Equatable, Sendable {
        var previous: ModelSelection
        var wasOnline: Bool
        var target: ModelSelection
        var runID: UUID?
        var reverting: Bool
    }
    var version = 1
    var current: ModelSelection
    var previous: ModelSelection?
    var previousWasOnline: Bool?
    var verifiedRunID: UUID?
    var pending: Pending?
}
struct SelectionStore {
    var url = URL.applicationSupportDirectory.appending(path: "Heretic Max Plus/Selection.json")
    var defaults = UserDefaults.standard

    // Lock a stable sibling, since the selection file itself is atomically replaced.
    // A second app must never recover another process's live switch.
    func reserve() throws -> FileHandle {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let lock = folder.appending(path: ".selection.lock")
        let fd = open(lock.path, O_CREAT | O_RDWR | O_NOFOLLOW | O_EXLOCK | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw AppFailure("Model selection is busy or unavailable. Check other copies of 0xTensor.") }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    var hasSavedChoice: Bool {
        FileManager.default.fileExists(atPath: url.path) || defaults.data(forKey: "preferredProfile") != nil
    }

    func load() throws -> SelectionRecord {
        if FileManager.default.fileExists(atPath: url.path) {
            let record = try JSONDecoder().decode(SelectionRecord.self, from: Data(contentsOf: url))
            guard record.version == 1 else { throw AppFailure("Unsupported model selection record.") }
            return record
        }
        let profile = try defaults.data(forKey: "preferredProfile").map {
            try JSONDecoder().decode(Profile.self, from: $0)
        } ?? Profile()
        let effort = Effort(rawValue: defaults.string(forKey: "defaultEffort") ?? "") ?? .auto
        return SelectionRecord(current: .init(profile: profile, effort: effort))
    }
    var selection: ModelSelection {
        // Workspace refuses engine startup on a damaged record; this read remains compatible
        // with legacy callers that cannot throw.
        (try? load().current) ?? .init(profile: Profile(), effort: .auto)
    }
    private func save(_ record: SelectionRecord) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(record).write(to: url, options: .atomic)
    }
    /// A first launch has nothing to restore. An explicit Mac recovery must
    /// preserve the broken record and cannot overwrite a newer file format.
    func recoverySnapshot() throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try StudioFiles.readDocument(url, limit: 1 << 20)
        struct Schema: Decodable { let version: Int }
        if let schema = try? JSONDecoder().decode(Schema.self, from: data), schema.version != 1 {
            throw AppFailure("This selection requires a different version of 0xTensor.")
        }
        return data
    }

    func publishReplacement(_ target: ModelSelection, replacing original: Data?) throws {
        guard try recoverySnapshot() == original else {
            throw AppFailure("The selection changed. Review the model again.")
        }
        if let original {
            let backup = url.deletingLastPathComponent().appending(path: "Selection-\(UUID()).backup")
            try original.write(to: backup, options: .withoutOverwriting)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
        }
        try save(SelectionRecord(current: target))
    }

    func saveManual(_ selection: ModelSelection) throws {
        let lease = try reserve()
        defer { try? lease.close() }
        guard try load().pending == nil else { throw AppFailure("Restore the interrupted switch first.") }
        try save(SelectionRecord(current: selection))
    }
    func saveEffort(_ effort: Effort) throws {
        let lease = try reserve()
        defer { try? lease.close() }
        var record = try load()
        guard record.pending == nil else { throw AppFailure("Restore the interrupted model switch first.") }
        record.current.effort = effort
        record.previous = nil
        record.previousWasOnline = nil
        record.verifiedRunID = nil
        try save(record)
    }
    func begin(previous: ModelSelection, wasOnline: Bool, target: ModelSelection, runID: UUID?, reverting: Bool = false) throws {
        var record = try load()
        guard record.pending == nil else { throw AppFailure("Restore the interrupted model switch first.") }
        record.current = previous
        record.pending = .init(previous: previous, wasOnline: wasOnline, target: target, runID: runID, reverting: reverting)
        try save(record)
    }
    func commit() throws {
        var record = try load()
        guard let pending = record.pending else { throw AppFailure("The model switch is no longer pending.") }
        record.current = pending.target
        record.previous = pending.reverting ? nil : pending.previous
        record.previousWasOnline = pending.reverting ? nil : pending.wasOnline
        record.verifiedRunID = pending.reverting ? nil : pending.runID
        record.pending = nil
        try save(record)
    }
    func restored() throws {
        var record = try load()
        guard let pending = record.pending else { return }
        record.current = pending.previous
        record.pending = nil
        try save(record)
    }
}
