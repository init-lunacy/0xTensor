import Foundation

/// Takes 20 ms windows after echo cancellation. All timing uses the sample clock.
struct TurnDetector {
    enum Event: Equatable { case duck, resume, onset, phrase(Data)
        /// Quiet long enough to transcribe early. `continued` withdraws that snapshot.
        case settled(Data), continued }
    private static let settleFrames = 8 // 160 ms, what Smart Turn was measured with.
    // Re-decoding a long phrase at every pause would cost more than it saves.
    static let settleLimit = 20 * 32000
    static let frame = 640
    private var pending = Data()
    private var history = Data()
    private var noise = 0.002
    private var voiced = 0
    private var quiet = 0
    private(set) var recording = false
    private(set) var level = 0.0
    private var ducked = false
    private var settled = false
    private var power = 0.0
    private(set) var spokenFrames = 0
    /// Speech in the current phrase, or the last one until the next begins.
    var spokenMS: Int { spokenFrames * 20 }
    // How loudly this call's own voice leaks back into the microphone.
    private var echoFloor = 0.012
    var pauseMS = 640
    private let adaptive: Bool
    private var longestPause = 0
    // A speaker who already hesitated in this phrase gets more time.
    // An isolated impulse does not shorten the next turn.
    var endpointMS: Int {
        let usual = adaptive ? min(1400, max(pauseMS, longestPause + 320)) : pauseMS
        guard let finished else { return usual }
        if finished >= Self.sure { return max(200, pauseMS * 3 / 8) }
        return finished < Self.unsure ? max(usual, min(1500, pauseMS * 2)) : usual
    }
    /// On 240 human recordings, both looks together caught 112 of 120 endings and cut into 3 of 120 pauses.
    static let sure = 0.9, unsure = 0.5
    private var finished: Double?
    /// How finished the speaker sounded at the pause that just settled.
    mutating func expect(_ probability: Double) { if settled { finished = probability } }

    mutating func feed(_ pcm: Data, replying: Bool) -> [Event] {
        var events: [Event] = []
        pending.append(pcm)
        while pending.count >= Self.frame {
            let frame = pending.prefix(Self.frame)
            let rms = frame.withUnsafeBytes { bytes -> Double in
                var power: Int64 = 0
                for x in bytes.bindMemory(to: Int16.self) { power += Int64(x) * Int64(x) }
                return sqrt(Double(power) / 320) / 32768
            }
            level = max(level * 0.72, min(1, sqrt(rms * 7)))
            let threshold = max(replying && !recording ? echoFloor : 0.006, min(noise * 3.2, 0.055))
            let speech = rms > threshold
            if !recording && !speech { noise = 0.96 * noise + 0.04 * rms }
            history.append(frame)
            pending.removeFirst(Self.frame)
            if speech {
                if recording, quiet >= 6 { longestPause = max(longestPause, quiet * 20) }
                if !recording && voiced == 0 { spokenFrames = 0; power = 0 }
                spokenFrames += 1
                power += rms
                voiced += 1
                quiet = 0
                if settled { settled = false; finished = nil; events.append(.continued) }
            } else {
                quiet += 1
                if quiet > 3 { voiced = 0 }
            }
            if !recording {
                if history.count > Self.frame * 22 { history.removeFirst(Self.frame) }
                if replying && !ducked && voiced >= 3 { ducked = true; events.append(.duck) }
                if ducked && quiet >= 5 { ducked = false; events.append(.resume) }
                if voiced >= (replying ? 12 : 5) {
                    recording = true
                    ducked = false
                    events.append(.onset)
                }
            } else if quiet * 20 >= endpointMS || history.count >= 59 * 32000 {
                events.append(.phrase(history))
                history = Data()
                voiced = 0
                quiet = 0
                recording = false
                settled = false
                finished = nil
                longestPause = 0
            } else if quiet == Self.settleFrames
                        || quiet == Self.settleFrames * 2 && (finished ?? 1) < Self.unsure {
                // Finished questions can sound open at first. Look once more before waiting longer.
                settled = true
                events.append(.settled(history))
            }
        }
        return events
    }

    mutating func finish() -> Data? {
        let phrase = recording && SpeechPCM.permits(history.count) ? history : nil
        let last = (echoFloor, spokenFrames, power)
        self = TurnDetector(pauseMS: pauseMS, adaptive: adaptive)
        (echoFloor, spokenFrames, power) = last
        return phrase
    }

    /// Call after a phrase proves to be the reply itself. Capped below ordinary speech.
    mutating func learnEcho() {
        guard spokenFrames > 0 else { return }
        echoFloor = min(0.04, max(echoFloor, power / Double(spokenFrames) * 1.25))
    }

    init(pauseMS: Int = 640, adaptive: Bool = false) {
        self.pauseMS = min(1400, max(400, pauseMS))
        self.adaptive = adaptive
    }
}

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
    private static func asks(_ reply: String) -> Bool {
        reply.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?")
    }

    private static let halts: Set<String> = ["stop", "wait", "no", "pause", "quiet", "enough", "hold"]
    private static let acknowledgments: Set<String> = [
        "yeah", "yes", "yep", "yup", "ok", "okay", "right", "sure", "mm", "mmm", "hm", "hmm", "mhm", "uh", "huh",
        "um", "ah", "oh", "wow", "cool", "nice", "great", "got", "it", "i", "see", "true", "exactly", "interesting",
    ]
    private static let digits = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]

    private static func tokens(_ text: String) -> [String] {
        text.lowercased().replacing("’", with: "").replacing("'", with: "")
            .split { !$0.isLetter && !$0.isNumber }
            .map { word in Int(word).flatMap { digits.indices.contains($0) ? digits[$0] : nil } ?? String(word) }
    }

    static func judge(_ words: String, reply: String, mayBeEcho: Bool = true) -> Self {
        let said = tokens(words)
        if said.isEmpty { return .acknowledgment }
        if said.count <= 3, said.contains(where: halts.contains) { return .claim }
        if mayBeEcho, repeats(said, tokens(reply)) { return .echo }
        // "Yeah" answers a question. Otherwise it means keep going.
        return !asks(reply) && said.count <= 4 && said.allSatisfy(acknowledgments.contains) ? .acknowledgment : .claim
    }

    /// "Stop" or "hold on" asks for quiet, not for another reply.
    static func hushes(_ words: String) -> Bool {
        let said = tokens(words)
        return said.count <= 5 && said.contains(where: hushes.contains) && said.allSatisfy(hushes.union(politeness).contains)
    }
    private static let hushes: Set<String> = ["stop", "wait", "pause", "quiet", "enough", "hold", "shush"]
    private static let politeness: Set<String> = [
        "ok", "okay", "please", "thats", "that", "is", "be", "on", "up", "it", "a", "no", "just", "sec", "second", "minute", "talking",
    ]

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
