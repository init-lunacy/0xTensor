import Foundation

typealias SpeechSink = @MainActor @Sendable (Data) async throws -> Void

/// A renderer belongs to one conversation and is never shared across clients.
@MainActor protocol LiveSpeech: AnyObject {
    func render(_ text: String, sink: @escaping SpeechSink) async throws
    func close()
}

@MainActor final class CPUVoice: LiveSpeech {
    static let root = URL.applicationSupportDirectory.appending(path: "0xTensor/Voices-v1")
    static var script: URL { Bundle.main.bundleURL.appending(path: "Contents/Resources/LiveSpeech.py") }
    static var available: Bool {
        FileManager.default.isExecutableFile(atPath: root.appending(path: "python/bin/python3").path) &&
        FileManager.default.fileExists(atPath: script.path)
    }
    private let streaming: Bool
    private let process = Process()
    private let input = Pipe(), output = Pipe()
    private var closed = false

    init(_ voice: LiveVoice, mode: MacSpeechMode = .pack) throws {
        let native = Bundle.main.bundleURL.appending(path: "Contents/Helpers/Phonon")
        let folder = Self.root.appending(path: "phonon-31m-en")
        streaming = mode != .pack
        if streaming && (voice != .phonon || !FileManager.default.isExecutableFile(atPath: native.path)) {
            throw LiveFailure("Streaming speech is unavailable.")
        }
        guard Self.available else { throw LiveFailure("Install the local voice pack on your Mac.") }
        process.executableURL = streaming ? native : Self.root.appending(path: "python/bin/python3")
        process.arguments = streaming ? [folder.path] : ["-I", "-S", "-B", Self.script.path, Self.root.path, voice.rawValue]
        process.environment = ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory(),
                               "TMPDIR": NSTemporaryDirectory(), "LANG": "en_US.UTF-8"]
        if mode == .compact {
            // Only this short-lived helper uses the space-efficient allocator.
            process.environment?["MallocSpaceEfficient"] = "1"
        }
        process.qualityOfService = .utility
        try process.run(input: input, output: output)
    }

    func close() {
        guard !closed else { return }
        closed = true
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
    }

    func render(_ text: String, sink: @escaping SpeechSink) async throws {
        guard !closed, process.isRunning else { throw LiveFailure("The local voice stopped. Try another voice.") }
        var line = try JSONEncoder().encode(text)
        line.append(10)
        let reader = output.fileHandleForReading
        let writer = input.fileHandleForWriting
        let message = line
        let timeout = Task { [weak self] in
            try await Task.sleep(for: .seconds(35))
            self?.close()
        }
        defer { timeout.cancel() }
        try await Task.detached(priority: .utility) { [streaming] in
            func read(_ count: Int) throws -> Data {
                guard let data = try reader.read(exactly: count) else {
                    throw LiveFailure("Speech synthesis stopped. Try a different local voice.")
                }
                return data
            }
            try writer.write(contentsOf: message)
            var total = 0
            repeat {
                let count = try read(4).reduce(0) { $0 * 256 + Int($1) }
                if streaming && count == 0 && total > 0 { break }
                total += count
                guard count > 0, count.isMultiple(of: 2), total <= 24 * 48000 else {
                    throw LiveFailure("Invalid voice response.")
                }
                try await sink(read(count))
            } while streaming
        }.value
    }
}

extension MacSpeechMode {
    /// Residency needs spare memory. At warning pressure replace the heavier
    /// per-clause WAV process with a short-lived native process instead.
    static func choose(voice: LiveVoice, stats: EngineStats?,
                       system: DispatchSource.MemoryPressureEvent, loaded: Bool = false) -> Self {
        guard voice == .phonon, let stats, stats.thermal_state == "nominal",
              ["normal", "warning"].contains(stats.memory_pressure),
              !system.contains(.critical) else { return .pack }
        let spare = stats.memory_governor?.host_headroom_bytes ?? 0
        // A loaded voice has already taken its memory. Reloading it for every line costs more.
        if loaded { return !system.contains(.warning) && spare >= 128 << 20 ? .streamed : .compact }
        return stats.memory_pressure == "normal" && !system.contains(.warning) && spare >= 512 << 20
            ? .streamed : .compact
    }
}

enum SpeechOverlap {
    static let preference = "live.earlySpeech"
    static let standard = true
    static func enabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: preference) as? Bool ?? standard
    }

    static func allowed(voice: LiveVoice, profile: Profile, stats: EngineStats?) -> Bool {
        voice == .phonon && profile == Profile() && stats?.thermal_state == "nominal"
            && ["normal", "warning"].contains(stats?.memory_pressure ?? "")
            && (stats?.memory_governor?.host_headroom_bytes ?? 0) >= 128 * 1024 * 1024
    }
}
