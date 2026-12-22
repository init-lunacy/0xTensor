import Foundation

/// Runs Nano outside the chat engine, so its Core ML memory is never counted against the model.
/// During a call `NanoResident` answers. Otherwise each recording gets a short-lived process.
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
        try Task.checkCancellation()
        try process.run(input: input, output: output)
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
