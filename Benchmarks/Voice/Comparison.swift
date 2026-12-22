import AVFoundation
import Speech
import whisper

enum LabError: LocalizedError {
    case measurement, load, decode, input, permission
    var errorDescription: String? {
        switch self {
        case .measurement: "Couldn’t read app memory on this device."
        case .load: "Couldn’t load the bundled Whisper model."
        case .decode: "Whisper couldn’t decode the clip."
        case .input: "Record at least half a second of audible speech."
        case .permission: "Allow Microphone in Settings → Apps → Voice Lab."
        }
    }
}

enum Engine: String, CaseIterable, Sendable {
    case apple = "SpeechAnalyzer"
    case whisper = "Whisper Base"
}

private final class Whisper {
    let context: OpaquePointer
    init(model: URL) throws {
        var params = whisper_context_default_params()
        #if targetEnvironment(simulator)
        params.use_gpu = false
        #else
        params.use_gpu = true
        #endif
        guard let context = whisper_init_from_file_with_params(model.path, params) else { throw LabError.load }
        self.context = context
    }
    deinit { whisper_free(context) }
    func decode(_ samples: [Float]) throws -> String {
        var params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
        params.n_threads = 4
        params.no_context = true
        params.no_timestamps = true
        params.print_realtime = false
        params.print_progress = false
        params.print_special = false
        params.print_timestamps = false
        params.temperature_inc = 0
        let code = "en".withCString { language in
            params.language = language
            return samples.withUnsafeBufferPointer {
                whisper_full(context, params, $0.baseAddress, Int32($0.count))
            }
        }
        guard code == 0 else { throw LabError.decode }
        return (0..<whisper_full_n_segments(context)).map {
            String(cString: whisper_full_get_segment_text(context, $0))
        }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum Comparison {
    static let locale = Locale(identifier: "en-US")
    typealias Progress = @Sendable (String) async -> Void
    private static var now: Double { ProcessInfo.processInfo.systemUptime * 1000 }

    private static func apple(_ samples: [Float]) async throws -> String {
        let module = try await AppleTranscription.prepare(locale)
        guard let source = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1),
              let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]),
              let pcm = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = pcm.floatChannelData?[0] else { throw SpeechFeed.Failure.badFormat }
        pcm.frameLength = pcm.frameCapacity
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: $0.count) }
        let feed = try SpeechFeed(from: source, to: target)
        feed.append(pcm)
        feed.finish()
        return try await AppleTranscription.recognize(module, feed: feed) { _ in }
    }

    private static func block(_ engine: Engine, _ takes: [Take], model: URL) async throws -> Score {
        let sampler = try Footprint()
        let start = now
        let decoder = engine == .whisper ? try Whisper(model: model) : nil
        if engine == .apple { _ = try await AppleTranscription.prepare(locale) }
        let setup = now - start
        var reads = [Reading]()
        for (i, take) in ([takes[0]] + takes).enumerated() {
            try Task.checkCancellation()
            let begin = now
            let output: String
            if let decoder { output = try decoder.decode(take.samples) }
            else { output = try await apple(take.samples) }
            let elapsed = now - begin
            if i > 0 { reads.append(Reading(take: take.id, text: output, milliseconds: elapsed)) }
        }
        let peak = sampler.peak
        return Score(engine: engine, reads: reads, setup: setup, peak: peak, growth: peak - sampler.baseline)
    }

    static func run(_ takes: [Take], model: URL, progress: Progress) async throws -> [Score] {
        guard !takes.isEmpty, takes.allSatisfy(\.ready) else { throw LabError.input }
        await progress("Preparing English speech assets…")
        _ = try await AppleTranscription.prepare(locale)
        var blocks = [Score]()
        for (index, engine) in [Engine.apple, .whisper, .whisper, .apple].enumerated() {
            try Task.checkCancellation()
            await progress("\(index + 1) of 4  ·  \(engine.rawValue)")
            let order = index < 2 ? takes : Array(takes.reversed())
            blocks.append(try await block(engine, order, model: model))
            try await Task.sleep(for: .milliseconds(300))
        }
        return Engine.allCases.map { engine in
            let pair = blocks.filter { $0.engine == engine }
            return Score(engine: engine, reads: pair.flatMap(\.reads),
                         setup: pair.map(\.setup).reduce(0, +) / 2,
                         peak: pair.map(\.peak).max()!, growth: pair.map(\.growth).max()!)
        }
    }
}
