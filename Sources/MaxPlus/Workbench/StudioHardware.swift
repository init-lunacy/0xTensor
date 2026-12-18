import Foundation
import IOKit
import IOKit.ps
import Metal

enum StudioHardware {
    static var power: String {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let source = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue()
        else { return "Unknown" }
        return source as String
    }
    static var thermal: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }
    static var gpuCores: Int {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault, IOServiceMatching("AGXAccelerator"))
        guard service != 0 else { return 0 }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(
            service, "gpu-core-count" as CFString, kCFAllocatorDefault, 0)
        return (value?.takeRetainedValue() as? NSNumber)?.intValue ?? 0
    }
    static var chip: String { MTLCreateSystemDefaultDevice()?.name ?? "Unknown Metal device" }
    static var llamaAvailable: Bool {
        Bundle.main.object(forInfoDictionaryKey: "StudioLlamaSHA") != nil
            && FileManager.default.isExecutableFile(atPath: LlamaBackend.binary)
    }
    static func availability(_ source: StudioSource) -> [StudioBackend] {
        StudioBackend.allCases.filter { backend in
            if backend == .llama && !llamaAvailable { return false }
            return backend.adapter.accepts(source)
        }
    }
    static func describe(_ source: StudioSource, root: URL) throws -> ModelInventory {
        try ModelInventory.read(
            source, root: root,
            workingSet: MTLCreateSystemDefaultDevice()?.recommendedMaxWorkingSetSize ?? 0)
    }
    static func inspect(_ options: StudioOptions, root: URL) async throws -> DeviceStamp {
        let inspection = Task.detached { try stamp(options, root: root) }
        let device = try await withTaskCancellationHandler {
            try await inspection.value
        } onCancel: {
            inspection.cancel()
        }
        try Task.checkCancellation()
        return device
    }
    static func stamp(_ options: StudioOptions, root: URL) throws -> DeviceStamp {
        try Listener.verifyInstallation(root)
        try Listener.verifyInstallation(root, manifestName: "StudioRuntime")
        if options.backends.contains(.stock) {
            try Listener.verifyInstallation(RuntimeChoice.stock.directory(root), manifestName: "Stock")
            try Listener.verifyInstallation(
                RuntimeChoice.stock.directory(root), manifestName: "StudioStock")
        }
        if options.backends.contains(.llama) {
            try Deployment(source: options.source, backend: .llama).verifyLlama()
        }
        let supported = availability(options.source)
        guard options.backends.allSatisfy(supported.contains) else {
            throw AppFailure("A requested backend is unavailable.")
        }
        let process = ProcessInfo.processInfo
        guard thermal != "critical", process.physicalMemory >= 16 << 30 else {
            throw AppFailure("Insufficient memory or critical thermal state.")
        }
        if let asset = options.source.asset {
            guard try ModelAsset.load(asset.directory, thorough: true) == asset else {
                throw AppFailure("Reimport the checkpoint.")
            }
        }
        var dependencies = [String]()
        for resource in [
            "Backend.json", "Stock.json", "StudioRuntime.json", "StudioStock.json", "StudioImport.py",
            "Managed.zsh", "Adapter.py", "LlamaHost.py", "Discovery.py", "Calibrate.py",
            "Routing/apex.py", "Routing/experiment.py", "Routing/finite.py", "Routing/compatibility.py",
            "Routing/accelerate.py",
        ] {
            guard let base = Bundle.main.resourceURL else {
                throw AppFailure("Missing application resources.")
            }
            dependencies.append(StudioFiles.digest(try Data(contentsOf: base.appending(path: resource))))
        }
        dependencies.append(Bundle.main.object(forInfoDictionaryKey: "StudioLlamaSHA") as? String ?? "-")
        var inputs = [options.source.id]
        var directories = [
            Weights.focus.directory(root),
            root.deletingLastPathComponent().appending(path: "Swift Local/models/Qwen4-35B-A3B-DFlash2"),
        ]
        if options.source.asset == nil {
            guard options.source.weights.available(root) else {
                throw AppFailure("Starting checkpoint is missing.")
            }
            directories.append(options.source.weights.directory(root))
            let building =
                options.tuning?.permitEdits != false && options.source.edits
                && options.axes.contains(.weights)
            if building {
                directories.append(Weights.imprint.directory(root))
                directories.append(Weights.m4.directory(root))
            }
            if options.source.weights == .adapter
                || building
            {
                directories.append(
                    root.deletingLastPathComponent().appending(path: "Heretic Trial/adapter"))
            }
        }
        for folder in Set(directories).sorted(by: { $0.path < $1.path }) {
            let files = try FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil)
            for file in files.sorted(by: { $0.path < $1.path })
            where ["safetensors", "json"].contains(file.pathExtension) {
                let metadata = try file.resourceValues(forKeys: [
                    .fileSizeKey, .contentModificationDateKey,
                ])
                inputs.append(
                    "\(file.lastPathComponent):\(metadata.fileSize ?? 0):\(metadata.contentModificationDate?.timeIntervalSince1970 ?? 0)"
                )
                if file.pathExtension == "json" {
                    inputs.append(StudioFiles.digest(try Data(contentsOf: file)))
                }
            }
        }
        return DeviceStamp(
            chip: chip, system: process.operatingSystemVersionString,
            engineHash: try StudioFiles.fingerprint(dependencies),
            modelHash: try StudioFiles.fingerprint(inputs), cores: process.activeProcessorCount,
            gpuCores: gpuCores,
            bytes: process.physicalMemory, lowPower: process.isLowPowerModeEnabled, power: power,
            available: supported, inventory: try describe(options.source, root: root))
    }
}
