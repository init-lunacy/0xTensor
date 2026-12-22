import AVFoundation

/// Bounded mono PCM buffer, shared by the device input tap and the fixture runner.
final class PCM: @unchecked Sendable {
    private let lock = NSLock()
    private var samples = [Float]()
    private var invalid = false
    private let converter: AVAudioConverter
    static let limit = 20
    init(_ source: AVAudioFormat) throws {
        guard source.sampleRate > 0, source.channelCount > 0,
              let mono = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1),
              let converter = AVAudioConverter(from: source, to: mono) else { throw LabError.input }
        self.converter = converter
        converter.primeMethod = .none
    }

    private final class SingleBuffer: @unchecked Sendable {
        var buffer: AVAudioPCMBuffer?
        init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }
        func read(_ state: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
            state.pointee = buffer == nil ? .noDataNow : .haveData
            defer { buffer = nil }
            return buffer
        }
    }
    func append(_ input: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        let capacity = ceil(Double(input.frameLength) * 16000 / converter.inputFormat.sampleRate) + 32
        guard input.format == converter.inputFormat,
              let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: UInt32(capacity)),
              let data = output.floatChannelData?[0] else { invalid = true; return }
        let once = SingleBuffer(input)
        var error: NSError?
        guard converter.convert(to: output, error: &error, withInputFrom: { _, state in once.read(state) }) != .error
        else { invalid = true; return }
        let count = min(Int(output.frameLength), Self.limit * 16000 - samples.count)
        samples.append(contentsOf: UnsafeBufferPointer(start: data, count: count))
    }

    func finish() throws -> [Float] {
        try lock.withLock {
            guard !invalid, samples.count >= 8000, samples.contains(where: { abs($0) > 0.001 }) else {
                throw LabError.input
            }
            return samples
        }
    }
}
