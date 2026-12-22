import AVFoundation
import Observation
import Speech

/// One input tap owns the converter. Only converted, independently allocated
/// buffers enter the analyzer. No audio file, socket, or pasteboard is involved.
@available(iOS 26, macOS 26, *)
final class SpeechFeed: @unchecked Sendable {
    enum Failure: Error { case unavailable, badFormat, noSpeech }
    private let converter: AVAudioConverter
    let stream: AsyncStream<AnalyzerInput>
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let lock = NSLock()

    init(from source: AVAudioFormat, to target: AVAudioFormat) throws {
        guard source.sampleRate > 0, source.channelCount > 0,
              let converter = AVAudioConverter(from: source, to: target) else { throw Failure.badFormat }
        self.converter = converter
        converter.primeMethod = .none
        (stream, input) = AsyncStream.makeStream(bufferingPolicy: .bufferingOldest(128))
    }

    /// The converter may ask more than once for the same chunk.
    private final class Chunk: @unchecked Sendable {
        var value: AVAudioPCMBuffer?
        init(_ value: AVAudioPCMBuffer) { self.value = value }
        func next(_ status: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
            status.pointee = value == nil ? .noDataNow : .haveData
            defer { value = nil }
            return value
        }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        let ratio = converter.outputFormat.sampleRate / converter.inputFormat.sampleRate
        let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * ratio)) + 16
        guard buffer.format == converter.inputFormat,
              let converted = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity)
        else { input.finish(); return }
        let chunk = Chunk(buffer)
        var error: NSError?
        let result = converter.convert(to: converted, error: &error) { _, status in chunk.next(status) }
        if result == .error { input.finish(); return }
        if converted.frameLength > 0 {
            if case .dropped = input.yield(AnalyzerInput(buffer: converted)) { input.finish() }
        }
    }
    func finish() { input.finish() }
}

@available(iOS 26, macOS 26, *)
enum AppleTranscription {
    static func prepare(_ language: Locale) async throws -> SpeechTranscriber {
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: language)
        else { throw SpeechFeed.Failure.unavailable }
        let module = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await install.downloadAndInstall()
        }
        try Task.checkCancellation()
        guard await AssetInventory.status(forModules: [module]) == .installed else {
            throw SpeechFeed.Failure.unavailable
        }
        return module
    }

    static func recognize(_ module: SpeechTranscriber, feed: SpeechFeed,
                          partial: @escaping @MainActor @Sendable (String) -> Void) async throws -> String {
        let analyzer = SpeechAnalyzer(modules: [module])
        return try await withTaskCancellationHandler {
            async let read: String = readText(module, partial: partial)
            do {
                guard let end = try await analyzer.analyzeSequence(feed.stream) else {
                    throw SpeechFeed.Failure.noSpeech
                }
                try await analyzer.finalizeAndFinish(through: end)
                return try await read
            } catch {
                await analyzer.cancelAndFinishNow()
                throw error
            }
        } onCancel: {
            feed.finish()
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    private static func readText(_ module: SpeechTranscriber,
                                 partial: @escaping @MainActor @Sendable (String) -> Void) async throws -> String {
        var confirmed = ""
        for try await result in module.results {
            try Task.checkCancellation()
            let next = confirmed + String(result.text.characters)
            if result.isFinal { confirmed = next }
            await partial(next)
        }
        return confirmed.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

