import Foundation

/// One request per process. Input is bounded 16 kHz signed little-endian mono.
/// The parent owns cancellation. Audio and transcript never appear in argv.
#if !os(iOS)
@main enum Nano {
    static func main() {
        do {
            let args = CommandLine.arguments
            // Populate Core ML's device cache without opening a microphone or reading stdin.
            if args.count == 3, args[2] == "--prepare" {
                _ = try NanoDecoder(directory: URL(filePath: args[1]))
                return
            }
            guard args.count == 4, let mode = CohereTranscriber.Mode(rawValue: args[2]) else { exit(2) }
            let directory = URL(filePath: args[1])
            let language = args[3] == "auto" ? nil : args[3]
            let bytes = try FileHandle.standardInput.readToEnd() ?? Data()
            let result = try NanoDecoder(directory: directory).transcribe(bytes, language: language, mode: mode)
            try FileHandle.standardOutput.write(contentsOf: Data(result.utf8))
        } catch { exit(5) }
    }

}
#endif

public final class NanoDecoder {
    private let model: CohereTranscriber
    public init(directory: URL) throws {
        model = try CohereTranscriber(modelDirectory: directory,
            assetsDirectory: directory.appending(path: "assets"), computeUnits: .cpuAndNeuralEngine)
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
