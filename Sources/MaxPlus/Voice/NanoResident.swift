import Foundation

/// One recognizer stays loaded for the length of a call. It needs about 130 MB, while
/// loading it again for every sentence takes longer than the transcription itself.
actor NanoResident {
    static let shared = NanoResident()
    private var worker: Worker?
    private var options: [String] = []
    private var busy = false
    private var warming: Task<Void, Never>?

    func open(mode: String, language: String) {
        guard worker == nil || options != [mode, language], NanoProvider.installed else { return }
        close()
        worker = try? Worker(options: [mode, language])
        options = [mode, language]
    }

    /// Decode a second of faint noise, so the first sentence never pays for loading.
    func warm() async {
        guard let worker, warming == nil else { return }
        let noise = (0..<16000).map { _ in Int16.random(in: -300...300).littleEndian }
        let pcm = noise.withUnsafeBufferPointer { Data(buffer: $0) }
        let task = Task.detached { _ = try? worker.transcribe(pcm) }
        warming = task
        await task.value
    }

    func close() {
        warming = nil
        worker?.close()
        worker = nil
        busy = false
    }

    /// Nil means use a separate process instead.
    func transcript(_ pcm: Data, mode: String, language: String) async -> String? {
        // A second process would load the same model again, more slowly.
        await warming?.value
        guard let worker, !busy, options == [mode, language], worker.process.isRunning else { return nil }
        busy = true
        let deadline = Task {
            do { try await Task.sleep(for: .seconds(45)) } catch { return }
            worker.process.terminate()
        }
        let text: String? = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: try? worker.transcribe(pcm)) }
        }
        deadline.cancel()
        guard self.worker === worker else { return nil } // Closed or replaced while waiting.
        busy = false
        if text == nil { close() }
        return text
    }

    /// `NanoSpeech --serve`: length-prefixed audio in, length-prefixed text out.
    private final class Worker: @unchecked Sendable { // Used by one request at a time.
        let process = Process()
        private let input = Pipe(), output = Pipe()

        init(options: [String]) throws {
            process.executableURL = NanoProvider.binary
            process.arguments = [NanoProvider.weights.path] + options + ["--serve"]
            try process.run(input: input, output: output)
        }

        func transcribe(_ pcm: Data) throws -> String? {
            var size = UInt32(pcm.count).bigEndian
            try input.fileHandleForWriting.write(contentsOf: Data(bytes: &size, count: 4) + pcm)
            let reader = output.fileHandleForReading
            guard let header = try reader.read(exactly: 4) else { return nil }
            let count = header.reduce(0) { $0 * 256 + Int($1) }
            guard count <= 32768, let text = try reader.read(exactly: count) else { return nil }
            return String(decoding: text, as: UTF8.self)
        }

        func close() {
            try? input.fileHandleForWriting.close()
            if process.isRunning { process.terminate() }
        }
    }
}
