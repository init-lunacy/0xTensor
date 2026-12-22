import Foundation
import Metal

struct MacCapacity: Sendable {
    let memory: Int64
    let metal: Int64
    let free: Int64?
    let llama: Bool
    let hot: Bool
    var mlx: Bool = StudioHardware.mlxAvailable

    static var current: Self {
        let thermal = ProcessInfo.processInfo.thermalState
        let disk = try? URL.homeDirectory.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey
        ])
        return Self(
            memory: Int64(ProcessInfo.processInfo.physicalMemory),
            metal: Int64(MTLCreateSystemDefaultDevice()?.recommendedMaxWorkingSetSize ?? 0),
            free: disk?.volumeAvailableCapacityForImportantUsage, llama: StudioHardware.llamaAvailable,
            hot: thermal == .serious || thermal == .critical)
    }
    var workingBudget: Int64 {
        min(22 << 30, memory * 3 / 4, metal > 0 ? metal : memory)
    }
}

struct ModelFit: Equatable {
    enum Level: String {
        case recommended = "Fits this Mac"
        case constrained = "Tight fit"
        case experimental = "Needs a draft"
        case unsupported = "Unavailable"
    }
    let level: Level
    let reason: String
    let resident: Int64
    var fits: Bool { level != .unsupported }

    static func estimatedMemory(bytes: Int64, splash: Bool) -> Int64 {
        let allowance = max(splash ? 4 << 30 : 1536 << 20, bytes / 6)
        return min(Int64.max - allowance, max(0, bytes)) + allowance
    }

    static func requiredSpace(_ package: ModelPackage, coreNeeded: Bool, staged: Int64 = 0) -> Int64 {
        let remaining = package.bytes - max(0, min(staged, package.bytes))
        return remaining + (coreNeeded ? 4 << 30 : 512 << 20)
    }

    static func assess(_ package: ModelPackage, mac: MacCapacity, coreNeeded: Bool, staged: Int64 = 0) -> Self {
        // Planning allowance only. Runtime admission and an actual local generation are separate checks.
        let gguf = package.format == .gguf
        let bytes = package.bytes
        let resident = estimatedMemory(bytes: bytes, splash: package.format == .mlx)
        func result(_ level: Level, _ reason: String) -> Self {
            Self(level: level, reason: reason, resident: resident)
        }
        if gguf && !mac.llama {
            return result(.unsupported, "This build has no verified llama.cpp engine.")
        }
        if package.format == .nativeMLX && !mac.mlx {
            return result(.unsupported, "This build has no verified MLX-LM provider manifest.")
        }
        let required = requiredSpace(package, coreNeeded: coreNeeded, staged: staged)
        if let free = mac.free, free < required {
            return result(.unsupported, "Free another \((required - free).diskLabel) for the remaining files and setup.")
        }
        if resident > mac.workingBudget {
            return result(.unsupported, "Exceeds the local engine or Metal memory budget.")
        }
        if package.format == .mlx {
            return result(
                .experimental,
                "Splash requires a matching local DFlash2 folder. Compatibility is checked during import."
            )
        }
        if mac.hot || resident * 10 >= mac.workingBudget * 8 {
            return result(
                .constrained,
                mac.hot
                    ? "High thermal load. Let the Mac cool before testing."
                    : "Close memory-heavy apps before loading.")
        }
        if package.format == .nativeMLX {
            return result(
                .recommended,
                "Up to 8K, text only. First use installs an 86 MB verified provider. Model architecture is checked on load."
            )
        }
        return result(
            .recommended,
            "Estimated for 8K text chat. Actual memory depends on architecture and context.")
    }
}

struct ModelPackage: Codable, Hashable, Identifiable, Sendable {
    enum Format: String, Codable, Sendable {
        case gguf = "GGUF"
        case mlx = "MLX"
        case nativeMLX = "MLX-LM"
    }
    let model: HubModel
    let format: Format
    let files: [HubFile]
    var name: String {
        switch format {
        case .gguf: files.first?.path ?? "GGUF"
        case .mlx: "Splash with local DFlash2 draft"
        case .nativeMLX: "MLX-LM text model"
        }
    }
    var id: String {
        StudioFiles.digest(Data([model.id, model.revision ?? "", name].joined(separator: "\n").utf8))
    }
    var bytes: Int64 { files.reduce(0) { $0 + $1.bytes } }
    var valid: Bool {
        let correctFormat =
            format == .gguf
            ? files.count == 1 && name.hasSuffix(".gguf") && files.first?.sha256 != nil
            : files.contains { $0.path == "config.json" }
                && files.contains { $0.path.hasSuffix(".safetensors") && $0.sha256 != nil }
        return correctFormat && HubValidation.identifier(model.id)
            && HubValidation.digest(model.revision, count: 40)
            && !files.isEmpty && files.count <= 256
            && Set(files.map { $0.path.lowercased() }).count == files.count
            && files.allSatisfy {
                HubValidation.supportedPath($0.path) && $0.bytes > 0
                    && $0.bytes <= HubValidation.maximumFileBytes
                    && (HubValidation.digest($0.sha256, count: 64)
                        || HubValidation.digest($0.gitBlobSHA1, count: 40))
            }
    }
    static func variants(_ detail: HubDetail) -> [Self] {
        if let task = detail.model.pipeline,
            ![
                "text-generation", "image-text-to-text", "conversational", "text2text-generation",
                "any-to-any",
            ].contains(task)
        {
            return []
        }
        let gguf = detail.files.filter {
            let name = $0.path.lowercased()
            return name.hasSuffix(".gguf") && !name.contains("mmproj") && !name.contains("adapter")
                && !name.contains("imatrix") && !name.contains("-of-") && $0.sha256 != nil
        }
        var result = gguf.map { Self(model: detail.model, format: .gguf, files: [$0]) }
        let safe = detail.files.filter { !$0.path.hasSuffix(".gguf") }
        if detail.model.tags.contains("mlx") || detail.model.id.lowercased().contains("mlx"),
            safe.contains(where: { $0.path == "config.json" }),
            safe.contains(where: { $0.path.hasSuffix(".safetensors") && $0.sha256 != nil }),
            !safe.contains(where: {
                $0.path == "adapter_config.json" || $0.path.contains("adapter_model")
            })
        {
            if detail.model.pipeline == nil || detail.model.pipeline == "text-generation" {
                result.append(Self(model: detail.model, format: .nativeMLX, files: safe))
            }
            result.append(Self(model: detail.model, format: .mlx, files: safe))
        }
        return result.filter(\.valid).sorted { $0.bytes < $1.bytes }
    }
}

extension Int64 {
    var diskLabel: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) }
}

/// Local engine availability is independent of optimization or benchmark history.
/// A read-only explanation of launch limits. File verification and probing stay in the switch.
struct EngineChoice {
    let backend: StudioBackend
    let reason: String
    var textOnly: Bool { backend == .llama || backend == .mlxLM }
    var contextLimit: Int { textOnly ? 8192 : 65536 }
    var limits: String {
        (textOnly ? "Text only · " : "") + "Up to \(contextLimit.formatted()) tokens"
    }

    static func unavailable(_ source: StudioSource) -> String {
        if source.asset?.nativeMLX == true { return "Use a build with the verified MLX-LM provider." }
        if source.asset?.gguf == true { return "Use a build with the verified llama.cpp engine." }
        return "Check the Splash installation and model files."
    }

    func profile(for source: StudioSource) -> Profile {
        var result = Profile(weights: source.weights, runtime: backend == .stock ? .stock : .tuned)
        if source.asset != nil {
            result.routing = .apex
            result.deployment = Deployment(source: source, backend: backend)
        }
        return result
    }

    static func resolve(_ source: StudioSource, available: [StudioBackend],
                        requested: StudioBackend? = nil, verified: StudioBackend? = nil,
                        context: Int? = nil) throws -> Self {
        let compatible = available.filter { $0.adapter.accepts(source) }
        let choice: Self
        if let requested {
            guard requested.adapter.accepts(source) else {
                throw AppFailure("\(requested.label) cannot use this model format.")
            }
            guard compatible.contains(requested) else {
                throw AppFailure("\(requested.label) is unavailable. Check the installed runtime.")
            }
            choice = Self(backend: requested, reason: "Selected explicitly")
        } else if let verified, compatible.contains(verified) {
            choice = Self(backend: verified, reason: "Last verified on this Mac")
        } else if let first = compatible.first {
            choice = Self(backend: first, reason: compatible.count > 1 ? "Model default" : "Only compatible engine installed")
        } else {
            throw AppFailure("No compatible engine is installed for this model.")
        }
        if let context, !(1...choice.contextLimit).contains(context) {
            throw AppFailure("\(choice.backend.label) allows at most \(choice.contextLimit) tokens of context.")
        }
        return choice
    }
}

enum StudioHardware {
    static var chip: String { MTLCreateSystemDefaultDevice()?.name ?? "Unknown Metal device" }
    static var llamaAvailable: Bool {
        let manager = FileManager.default
        guard manager.isExecutableFile(atPath: LlamaBackend.binary) else { return false }
        if LlamaBackend.bundled {
            guard let resources = Bundle.main.resourceURL else { return false }
            return manager.isReadableFile(atPath: resources.appending(path: "Llama.json").path)
        }
        return Bundle.main.object(forInfoDictionaryKey: "StudioLlamaSHA") != nil
    }
    static var mlxAvailable: Bool {
        Bundle.main.url(forResource: "MLXLock", withExtension: "json", subdirectory: "Distribution") != nil
    }
    static func availability(_ source: StudioSource) -> [StudioBackend] {
        StudioBackend.allCases.filter { backend in
            if backend == .llama && !llamaAvailable { return false }
            if backend == .mlxLM && !mlxAvailable { return false }
            return backend.adapter.accepts(source)
        }
    }
    static func describe(_ source: StudioSource, root: URL) throws -> ModelInventory {
        try ModelInventory.read(
            source, root: root,
            workingSet: MTLCreateSystemDefaultDevice()?.recommendedMaxWorkingSetSize ?? 0)
    }
}
