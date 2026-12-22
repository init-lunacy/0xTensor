import Foundation

/// One request per process, or many with --serve. Input is bounded 16 kHz signed little-endian mono.
/// The parent owns cancellation. Audio and transcript never appear in argv.
#if !os(iOS)
@main enum Nano {
    static func main() {
        do {
            let args = CommandLine.arguments
            // Populate Core ML's device cache without opening a microphone or reading stdin.
            if args.count == 3, args[2] == "--prepare" {
                try NanoDecoder(directory: URL(filePath: args[1])).warm()
                return
            }
            guard args.count == 4 || args.count == 5 && args[4] == "--serve", let mode = CohereTranscriber.Mode(rawValue: args[2]) else { exit(2) }
            let directory = URL(filePath: args[1])
            let language = args[3] == "auto" ? nil : args[3]
            if args.count == 5 { return try serve(NanoDecoder(directory: directory), language: language, mode: mode) }
            let bytes = try FileHandle.standardInput.readToEnd() ?? Data()
            let result = try NanoDecoder(directory: directory).transcribe(bytes, language: language, mode: mode)
            try FileHandle.standardOutput.write(contentsOf: Data(result.utf8))
        } catch { exit(5) }
    }

    /// Length-prefixed audio in, length-prefixed text out. An empty reply means nothing was understood.
    private static func serve(_ decoder: NanoDecoder, language: String?, mode: CohereTranscriber.Mode) throws {
        func read(_ count: Int) throws -> Data? {
            var data = Data()
            while data.count < count {
                guard let next = try FileHandle.standardInput.read(upToCount: count - data.count), !next.isEmpty else { return nil }
                data.append(next)
            }
            return data
        }
        while let header = try read(4) {
            let count = header.reduce(0) { $0 * 256 + Int($1) }
            guard count <= 3_840_000, let audio = try read(count) else { return }
            let text = autoreleasepool { (try? decoder.transcribe(audio, language: language, mode: mode)) ?? "" }
            var size = UInt32(text.utf8.count).bigEndian
            try FileHandle.standardOutput.write(contentsOf: Data(bytes: &size, count: 4) + Data(text.utf8))
        }
    }
}
#endif

public final class NanoDecoder {
    private let model: CohereTranscriber
    public init(directory: URL) throws {
        model = try CohereTranscriber(modelDirectory: directory,
            assetsDirectory: directory.appending(path: "assets"), computeUnits: .cpuAndNeuralEngine)
    }

    /// Loading alone leaves part of the model uncompiled. After an install, the first real
    /// sentence would then wait 20 seconds or more. Decode a second of faint noise instead.
    public func warm() {
        let noise = (0..<16000).map { _ in Int16.random(in: -300...300).littleEndian }
        _ = try? transcribe(noise.withUnsafeBufferPointer { Data(buffer: $0) })
    }

    public func transcribe(_ bytes: Data, language: String? = "en",
                           mode: CohereTranscriber.Mode = .verbatim) throws -> String {
        guard (8000...3_840_000).contains(bytes.count), bytes.count.isMultiple(of: 2)
        else { throw CocoaError(.fileReadCorruptFile) }
        let samples = bytes.withUnsafeBytes { raw in
            raw.bindMemory(to: Int16.self).map { Float(Int16(littleEndian: $0)) / 32768 }
        }
        guard samples.contains(where: { abs($0) > 0.001 }) else { throw CocoaError(.fileReadCorruptFile) }
        var pieces: [String] = []
        for range in Self.segments(samples) {
            try Task.checkCancellation()
            let text = try autoreleasepool {
                try model.transcribe(samples: Array(samples[range]), language: language,
                                     mode: mode, useBoundaryHead: false).text
            }
            pieces.append(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let result = pieces.filter { !$0.isEmpty }.joined(separator: " ")
        guard !result.isEmpty, result.utf8.count <= 32768 else { throw CocoaError(.fileReadCorruptFile) }
        return result
    }

    /// Prefer quiet boundaries within the model's 30-second context.
    static func segments(_ x: [Float]) -> [Range<Int>] {
        var start = 0
        var ranges: [Range<Int>] = []
        while x.count - start > 480000 {
            let center = start + 400000
            var best = Float.infinity
            var split = center
            for offset in stride(from: center - 48000, through: center + 48000, by: 800) {
                let energy = x[offset..<offset+1600].reduce(Float.zero) { $0 + $1*$1 }
                if energy < best { best = energy; split = offset + 800 }
            }
            ranges.append(start..<split)
            start = split
        }
        ranges.append(start..<x.count)
        return ranges
    }
}
