import Foundation

/// A short-lived inference process keeps Core ML allocations out of the chat engine.
struct NanoProvider: TranscriptionProvider {
    let mode, language: String
    static var binary: URL { Bundle.main.bundleURL.appending(path: "Contents/Helpers/NanoSpeech") }
    static var weights: URL { Bundle.main.bundleURL.appending(path: "Contents/Resources/TranscribeNano") }
    static var installed: Bool {
        FileManager.default.isExecutableFile(atPath: binary.path) &&
            FileManager.default.fileExists(atPath: weights.appending(path: "decoder_meta.json").path)
    }

    func transcript(_ pcm: Data) async throws -> String {
        guard Self.installed else { throw VoiceFailure("This build is missing the Nano model.") }
        guard SpeechPCM.permits(pcm.count) else { throw VoiceFailure("Check the audio length.") }
        if let text = await NanoResident.shared.transcript(pcm, mode: mode, language: language) { return text }
        try Task.checkCancellation()
        return try await Self.run(arguments: [mode, language], pcm: pcm)
    }

    static func prepare() async throws {
        guard installed else { return }
        _ = try await run(arguments: ["--prepare"], pcm: nil)
    }

    private static func run(arguments: [String], pcm: Data?) async throws -> String {
        let process = Process()
        let input = Pipe(), output = Pipe()
        process.executableURL = binary
        process.arguments = [weights.path] + arguments
        // Interrupting a helper can close its read end during a write.
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
            throw VoiceFailure("Couldn’t prepare the voice transport.")
        }
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try Task.checkCancellation()
        try process.run()
        let deadline = Task {
            do { try await Task.sleep(for: .seconds(70)) } catch { return }
            if process.isRunning { process.terminate() }
        }
        defer { deadline.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        if let pcm { try input.fileHandleForWriting.write(contentsOf: pcm) }
                        try input.fileHandleForWriting.close()
                        let data = try output.fileHandleForReading.readToEnd() ?? Data()
                        process.waitUntilExit()
                        guard process.terminationStatus == 0, data.isEmpty == (pcm == nil), data.count <= 32768,
                              let text = String(data: data, encoding: .utf8) else {
                            throw VoiceFailure("Nano couldn’t transcribe that recording. Check the language and microphone.")
                        }
                        continuation.resume(returning: text)
                    } catch {
                        try? input.fileHandleForWriting.close()
                        if process.isRunning { process.terminate() }
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}

/// One recognizer stays loaded for the length of a call. It needs about 130 MB, while
/// loading it again for every sentence takes longer than the transcription itself.
actor NanoResident {
    static let shared = NanoResident()
    private final class Worker: @unchecked Sendable { // Used by one request at a time.
        let process = Process(), input = Pipe(), output = Pipe()
    }
    private var worker: Worker?
    private var options: [String] = []
    private var busy = false

    func open(mode: String, language: String) {
        guard worker == nil || options != [mode, language], NanoProvider.installed else { return }
        close()
        let next = Worker()
        next.process.executableURL = NanoProvider.binary
        next.process.arguments = [NanoProvider.weights.path, mode, language, "--serve"]
        guard fcntl(next.input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else { return }
        next.process.standardInput = next.input
        next.process.standardOutput = next.output
        next.process.standardError = FileHandle.nullDevice
        guard (try? next.process.run()) != nil else { return }
        worker = next
        options = [mode, language]
    }

    func close() {
        if let worker {
            try? worker.input.fileHandleForWriting.close()
            if worker.process.isRunning { worker.process.terminate() }
        }
        worker = nil
        busy = false
    }

    /// Nil means use a separate process instead.
    func transcript(_ pcm: Data, mode: String, language: String) async -> String? {
        guard let worker, !busy, options == [mode, language], worker.process.isRunning else { return nil }
        busy = true
        let deadline = Task {
            do { try await Task.sleep(for: .seconds(45)) } catch { return }
            worker.process.terminate()
        }
        let text: String? = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: try? {
                    func read(_ count: Int) throws -> Data {
                        var data = Data()
                        while data.count < count {
                            guard let next = try worker.output.fileHandleForReading.read(upToCount: count - data.count),
                                  !next.isEmpty else { throw CancellationError() }
                            data.append(next)
                        }
                        return data
                    }
                    var size = UInt32(pcm.count).bigEndian
                    try worker.input.fileHandleForWriting.write(contentsOf: Data(bytes: &size, count: 4) + pcm)
                    let count = try read(4).reduce(0) { $0 * 256 + Int($1) }
                    guard count <= 32768 else { throw CancellationError() }
                    return String(decoding: try read(count), as: UTF8.self)
                }())
            }
        }
        deadline.cancel()
        guard self.worker === worker else { return nil }
        busy = false
        if text == nil { close() }
        return text
    }
}
