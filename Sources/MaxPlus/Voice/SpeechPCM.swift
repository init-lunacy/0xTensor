import AVFoundation

/// Stereo and hardware sample rates end here. Only bounded mono PCM16 leaves this capture.
final class SpeechPCM: @unchecked Sendable {
    static let rate = 16_000
    static let maxBytes = 120 * rate * 2
    static func permits(_ bytes: Int) -> Bool {
        (8000...maxBytes).contains(bytes) && bytes.isMultiple(of: 2)
    }
    enum Failure: Error { case format, short, overflow }
    private let converter: AVAudioConverter
    private let lock = NSLock()
    private var data = Data()
    private var sourceFrames = 0
    private var failure: Failure?
    private var closed = false

    init(_ format: AVAudioFormat) throws {
        guard format.sampleRate > 0, format.channelCount > 0,
              let mono = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: format, to: mono) else { throw Failure.format }
        self.converter = converter
        converter.primeMethod = .none
    }

    private final class Input: @unchecked Sendable {
        var chunk: AVAudioPCMBuffer?
        init(_ chunk: AVAudioPCMBuffer) { self.chunk = chunk }
        func read(_ status: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
            status.pointee = chunk == nil ? .noDataNow : .haveData
            defer { chunk = nil }
            return chunk
        }
    }

    func append(_ samples: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard !closed, failure == nil else { return }
        sourceFrames += Int(samples.frameLength)
        let capacity = ceil(Double(samples.frameLength) * 16000 / converter.inputFormat.sampleRate) + 32
        guard samples.format == converter.inputFormat,
              let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: UInt32(capacity)),
              let bytes = output.int16ChannelData?[0] else { failure = .format; return }
        let input = Input(samples)
        var error: NSError?
        guard converter.convert(to: output, error: &error, withInputFrom: { _, status in input.read(status) }) != .error
        else { failure = .format; return }
        let count = Int(output.frameLength) * 2
        guard data.count + count <= Self.maxBytes else { failure = .overflow; return }
        data.append(UnsafeRawBufferPointer(start: bytes, count: count).bindMemory(to: UInt8.self))
    }

    /// Drain for a continuous call, retaining the resampler's fractional state.
    func drain() -> Data? {
        lock.withLock {
            guard failure == nil, !closed else { return nil }
            defer { data = Data(); sourceFrames = 0 }
            return data
        }
    }

    func finish() throws -> Data {
        try lock.withLock {
            guard !closed else { throw Failure.short }
            closed = true
            defer { data = Data() }
            if let failure { throw failure }
            // A converter may retain a partial output packet until the input ends.
            guard let tail = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: 2048),
                  let bytes = tail.int16ChannelData?[0] else { throw Failure.format }
            let frames = Int((Double(sourceFrames) * Double(Self.rate) / converter.inputFormat.sampleRate).rounded())
            guard frames <= Self.maxBytes / 2 else { throw Failure.overflow }
            while data.count < frames * 2 {
                var error: NSError?
                let status = converter.convert(to: tail, error: &error) { _, input in
                    input.pointee = .endOfStream
                    return nil
                }
                guard status != .error else { throw Failure.format }
                let count = min(Int(tail.frameLength) * 2, frames * 2 - data.count)
                data.append(UnsafeRawBufferPointer(start: bytes, count: count).bindMemory(to: UInt8.self))
                if status == .endOfStream || count == 0 { break }
                tail.frameLength = 0
            }
            guard Self.permits(data.count) else { throw Failure.short }
            return data
        }
    }
}
