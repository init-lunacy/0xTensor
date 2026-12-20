import Foundation

/// Reuse only artifacts verified in this run. Every launch still checks the
/// active edit shard, configuration and selector. Never trust an interrupted build.
struct BuiltArtifacts {
    private var targets = Set<ProjectionMix>()
    private var selectors = Set<Int>()
    mutating func record(_ recipe: DiscoveryRecipe) {
        if let mix = recipe.target { targets.insert(mix) }
        selectors.insert(recipe.selector)
    }
    func remaining(_ recipe: DiscoveryRecipe?) -> DiscoveryRecipe? {
        guard var recipe else { return nil }
        if let mix = recipe.target, targets.contains(mix) { recipe.target = nil }
        if selectors.contains(recipe.selector) { recipe.selector = 0 }
        return recipe.needsBuild ? recipe : nil
    }
}

/// Sole owner of the isolated calibration process. The lab owns engine transitions and UI state.
@MainActor final class ModelBuilder {
    private var worker: Process?
    func cancel() {
        if let worker, worker.isRunning { worker.terminate() }
    }

    /// Catch missing inputs before the lengthy opening control. The builder hashes the inputs on use.
    nonisolated static func checkDiscoveryInputs(_ root: URL) throws {
        let outputs = root.deletingLastPathComponent()
        let files = [
            "Heretic Trial/adapter/adapter_model.safetensors",
            "Heretic Trial/adapter/adapter_config.json",
            "Heretic M4/Model SHA256.txt", "Swift Local/models/Qwen4-35B-A3B-DFlash2/model.safetensors",
            "Swift Local/runtime/engine/splash", "../work/tune/im4-error.json",
            "../work/tune/raw", "../work/max/diagonal.npy",
        ]
        guard [Weights.focus, .imprint, .m4].allSatisfy({ $0.available(root) }) else {
            throw AppFailure("Discover needs the original Focus, Imprint and M4 installations.")
        }
        for name in files
        where !FileManager.default.isReadableFile(
            atPath: outputs.appending(path: name).standardizedFileURL.path)
        {
            throw AppFailure("Missing discovery input · " + name)
        }
    }

    func run(
        _ weight: Weights, root: URL, recipe: DiscoveryRecipe?,
        onProgress: (String, Double) -> Void
    ) async throws -> String? {
        try Task.checkCancellation()
        guard worker == nil,
            recipe.map({ $0.valid && $0.needsBuild && weight == .focus }) ?? weight.custom,
            let script = Bundle.main.url(
                forResource: recipe == nil ? "Calibrate" : "Discovery", withExtension: "py")
        else { throw AppFailure("The calibration tool is missing.") }
        try await Task.detached { try RuntimeIntegrity.verify(root, studio: false) }.value
        try Task.checkCancellation()
        let process = Process()
        let pipe = Pipe()
        process.currentDirectoryURL = root
        process.executableURL = root.appending(path: "runtime/python/bin/python3")
        process.arguments =
            [
                "-I", "-B", script.path, root.deletingLastPathComponent().path,
            ] + (recipe?.buildArguments ?? [String(weight.bits), String(weight.group)])
        process.environment = [
            "HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin", "TMPDIR": NSTemporaryDirectory(),
            "LANG": "en_US.UTF-8",
        ]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        worker = process
        defer {
            if process.isRunning { process.terminate() }
            worker = nil
        }
        struct Event: Decodable {
            struct Result: Decodable {
                let weightedError, uncalibratedError: Double
                enum CodingKeys: String, CodingKey {
                    case weightedError = "weighted_error"
                    case uncalibratedError = "uncalibrated_error"
                }
            }
            let event: String
            let message: String?
            let completed, total: Int?
            let result: Result?
        }
        var complete = false
        var failure: String?
        var summary: String?
        for try await line in pipe.fileHandleForReading.bytes.lines {
            try Task.checkCancellation()
            let event = try JSONDecoder().decode(Event.self, from: Data(line.utf8))
            if event.event == "complete" { complete = true }
            if event.event == "progress", let a = event.completed, let b = event.total, b > 0 {
                onProgress((event.message ?? "Fitting") + " · \(a)/\(b)", Double(a) / Double(b))
            }
            if event.event == "error" { failure = event.message }
            if let r = event.result, r.uncalibratedError > 0 {
                summary = String(
                    format: "44 projections · %.1f%% less weighted error than the initial fit",
                    100 * (1 - r.weightedError / r.uncalibratedError))
            }
        }
        while process.isRunning { try await Task.sleep(for: .milliseconds(50)) }
        try Task.checkCancellation()
        guard process.terminationStatus == 0, complete, summary != nil || recipe != nil,
            weight.available(root)
        else {
            throw AppFailure(
                failure ?? "Calibration failed. Check storage and the original calibration files.")
        }
        return summary
    }
}
