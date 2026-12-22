import AVFAudio
import Foundation
import Speech

/// Feed synthetic PCM through exactly the converter and progressive decoder
/// used by the phone, without recording a microphone or playing audio.
@main enum SpeechProbe {
    static func main() async throws {
        for file in CommandLine.arguments.dropFirst() {
            let input = try AVAudioFile(forReading: URL(filePath: file))
            let module = try await AppleTranscription.prepare(Locale(identifier: "en-US"))
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module])
            else { throw SpeechFeed.Failure.badFormat }
            let pipe = try SpeechFeed(from: input.processingFormat, to: format)
            async let output = AppleTranscription.recognize(module, feed: pipe) { _ in }
            while input.framePosition < input.length {
                let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 4096)!
                try input.read(into: buffer)
                pipe.append(buffer)
            }
            pipe.finish()
            let result = try await output
            guard !result.isEmpty else { throw SpeechFeed.Failure.noSpeech }
            print(result)
        }
    }
}
