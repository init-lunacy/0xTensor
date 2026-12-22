import Foundation

/// Decide what a sound during a reply meant. Playback is paused, not lost, until then.
enum Interruption: Equatable {
    case echo, acknowledgment, claim
    /// Sustained speech over a paused reply is a claim, whatever the words turn out to be.
    static let sustainedMS = 1200
    /// Without a transcript, anything shorter than this is treated as noise.
    static let unclearMS = 500
    /// Pausing playback ends its echo. Speech that carries on past this is a person.
    static let echoMS = 600

    /// Whether a sound could be the reply itself. Just after a question it is more likely the answer.
    static func mayBeEcho(spokenMS: Int, playing: Bool, reply: String) -> Bool {
        spokenMS < echoMS && (playing || !asks(reply))
    }

    static func judge(_ words: String, reply: String, mayBeEcho: Bool = true) -> Self {
        let said = tokens(words)
        if said.isEmpty { return .acknowledgment }
        if said.count <= 3, said.contains(where: quietWords.union(["no"]).contains) { return .claim }
        if mayBeEcho, repeats(said, tokens(reply)) { return .echo }
        // "Yeah" answers a question. Otherwise it means keep going.
        return !asks(reply) && said.count <= 4 && said.allSatisfy(acknowledgments.contains) ? .acknowledgment : .claim
    }

    /// "Stop" or "hold on" asks for quiet, not for another reply.
    static func asksForQuiet(_ words: String) -> Bool {
        let said = tokens(words)
        return said.count <= 5 && said.contains(where: quietWords.contains)
            && said.allSatisfy(quietWords.union(quietFillers).contains)
    }

    private static let quietWords: Set<String> = ["stop", "wait", "pause", "quiet", "enough", "hold", "shush"]
    private static let quietFillers: Set<String> = [
        "ok", "okay", "please", "thats", "that", "is", "be", "on", "up", "it", "a", "no", "just", "sec", "second", "minute", "talking",
    ]
    private static let acknowledgments: Set<String> = [
        "yeah", "yes", "yep", "yup", "ok", "okay", "right", "sure", "mm", "mmm", "hm", "hmm", "mhm", "uh", "huh",
        "um", "ah", "oh", "wow", "cool", "nice", "great", "got", "it", "i", "see", "true", "exactly", "interesting",
    ]
    private static let digits = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]

    private static func asks(_ reply: String) -> Bool {
        reply.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?")
    }

    private static func tokens(_ text: String) -> [String] {
        text.lowercased().replacing("’", with: "").replacing("'", with: "")
            .split { !$0.isLetter && !$0.isNumber }
            .map { word in Int(word).flatMap { digits.indices.contains($0) ? digits[$0] : nil } ?? String(word) }
    }

    /// A nearly verbatim run of the reply. Quoting a word or two inside a new question is not.
    private static func repeats(_ said: [String], _ reply: [String]) -> Bool {
        guard said.count <= 40, !reply.isEmpty else { return false }
        if said.count == 1 { return said[0].count >= 5 && reply.contains(said[0]) }
        let needed = said.count == 2 ? 2 : Int((Double(said.count) * 0.8).rounded(.up))
        let width = said.count + (said.count == 2 ? 0 : 2)
        for start in reply.indices {
            let window = reply[start..<min(reply.count, start + width)]
            if window.count < needed { break }
            var row = [Int](repeating: 0, count: window.count + 1)
            for word in said {
                var diagonal = 0
                for (i, other) in window.enumerated() {
                    let above = row[i + 1]
                    row[i + 1] = word == other ? diagonal + 1 : max(above, row[i])
                    diagonal = above
                }
            }
            if row.last! >= needed { return true }
        }
        return false
    }
}
