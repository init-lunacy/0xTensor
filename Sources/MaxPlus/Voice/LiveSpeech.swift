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
        // Interrupting a helper can close its read end during a write.
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
            throw VoiceFailure("Couldn’t prepare the voice transport.")
        }
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.qualityOfService = .utility
        try process.run()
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
                var data = Data()
                while data.count < count {
                    guard let next = try reader.read(upToCount: count - data.count), !next.isEmpty else {
                        throw LiveFailure("Speech synthesis stopped. Try a different local voice.")
                    }
                    data.append(next)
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
                       system: DispatchSource.MemoryPressureEvent) -> Self {
        guard voice == .phonon, let stats, stats.thermal_state == "nominal",
              ["normal", "warning"].contains(stats.memory_pressure),
              !system.contains(.critical) else { return .pack }
        let spare = stats.memory_governor?.host_headroom_bytes ?? 0
        return stats.memory_pressure == "normal" && !system.contains(.warning) && spare >= 512 << 20
            ? .streamed : .compact
    }
}

enum SpeechOverlap {
    static let preference = "live.earlySpeech"

    static func allowed(voice: LiveVoice, profile: Profile, stats: EngineStats?) -> Bool {
        voice == .phonon && profile == Profile() && stats?.thermal_state == "nominal"
            && ["normal", "warning"].contains(stats?.memory_pressure ?? "")
            && (stats?.memory_governor?.host_headroom_bytes ?? 0) >= 128 * 1024 * 1024
    }
}

/// Emit stable clauses without speaking partial tokens, hidden reasoning or code fences.
struct SpokenClauses {
    private var consumed = 0
    private var inCode = false

    // Only the opening sentence can overlap decoding. Preview with a copy so
    // incomplete fragments, markup and length breaks never advance the cursor.
    mutating func opening(_ answer: String) -> String? {
        guard consumed == 0 else { return nil }
        var preview = self
        let prefix = String(answer.prefix(112))
        guard let text = preview.next(prefix, final: false, minimumLength: 2),
              preview.consumed <= 110,
              let end = text.last, ".!?。！？".contains(end),
              !prefix.prefix(preview.consumed).contains(where: { "`<>[]\n".contains($0) }),
              let word = text.split(separator: " ").last else { return nil }
        if end == "." {
            let stem = word.dropLast().lowercased()
            guard stem.count > 1, !stem.contains("."),
                  !["dr","mr","ms","mrs","prof","jr","sr","st","vs","etc","no","fig"].contains(stem)
            else { return nil }
        }
        self = preview
        return text
    }

    mutating func next(_ answer: String, final: Bool, minimumLength: Int = 9) -> String? {
        while consumed < answer.count {
            let rest = answer.dropFirst(consumed)
            var length = 0
            if rest.hasPrefix("```") {
                inCode.toggle()
                consumed += 3
                continue
            }
            for c in rest.prefix(170) {
                if c == "`" { break }
                length += 1
                if c == "\n" || (c.isWhitespace && length >= 110) { break }
                if ".!?。！？".contains(c), length >= minimumLength {
                    let next = rest.dropFirst(length).first
                    if next?.isWhitespace == true || (next == nil && final) { break }
                }
            }
            if length == 0 {
                if !final && rest.count < 3 { return nil }
                consumed += 1
                continue
            }
            if length == rest.count && !final && length < 170 { return nil }
            consumed += length
            if inCode { continue }
            let text = rest.prefix(length).filter { !"*#_~".contains($0) }
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if text.contains(where: { $0.isLetter || $0.isNumber }) { return text }
        }
        return nil
    }
}
