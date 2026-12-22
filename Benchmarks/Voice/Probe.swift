import Foundation
import AVFAudio

@main enum Probe {
    static func main() async throws {
        precondition(Words.tokens("I’m here, HI!") == ["im", "here", "hi"])
        precondition(Words.errors(["a","b","c"], ["a","d","c","e"]) == 2)
        precondition(Words.errors(["a","b"], []) == 2)
        let refs = [
            "Compare Max Plus with Swift Imprint and show the result as a chart.",
            "Move the meeting from Thursday to Friday at nine thirty. How many people are coming?",
            "Please open zero X Tensor on my iPhone and set thinking effort to extra high.",
            "The download was 64 megabytes and the second run reached 118 tokens per second."
        ]
        let takes = try refs.enumerated().map { i, text in
            let file = try AVAudioFile(forReading: URL(filePath: ".build/check\(i+1).aiff"))
            let pcm = try PCM(file.processingFormat)
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2048)!
            while file.framePosition < file.length {
                try file.read(into: buffer)
                pcm.append(buffer)
            }
            return Take(id: i, reference: text, samples: try pcm.finish())
        }
        let scores = try await Comparison.run(takes, model: URL(filePath: ".build/mobile-voice/ggml-base.bin")) { print($0) }
        for score in scores {
            precondition(score.reads.count == 8 && score.peak > 0)
            print(score.id, score.summary(takes))
            for read in score.reads.prefix(4) { print(read.text) }
        }
    }
}
