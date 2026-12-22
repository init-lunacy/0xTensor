import Foundation

/// Finds where a person starts, pauses and finishes, from loudness alone. `expect` adds
/// Smart Turn's opinion of each pause. Takes 20 ms windows after echo cancellation, and
/// all timing uses the sample clock.
struct TurnDetector {
    enum Event: Equatable {
        /// A sound over a reply: lower the reply, or restore it if the sound was brief.
        case duck, resume
        /// Somebody is speaking.
        case onset
        /// They went quiet and may have finished. `continued` withdraws this.
        case settled(Data), continued
        /// They finished. The audio of the whole phrase.
        case phrase(Data)
    }

    static let frame = 640
    /// 160 ms, the silence Smart Turn was measured with.
    private static let settleFrames = 8
    /// Decoding a longer phrase again at every pause would cost more than it saves.
    static let settleLimit = 20 * 32000
    private static let phraseLimit = 59 * 32000
    /// On 240 human recordings, both looks together caught 112 of 120 endings and cut into 3 of 120 pauses.
    static let sure = 0.9, unsure = 0.5

    let pauseMS: Int
    private let adaptive: Bool

    // The room, kept for the whole call.
    private(set) var level = 0.0
    private var noise = 0.002
    /// How loudly this call's own voice leaks back into the microphone.
    private var echoFloor = 0.012
    private var pending = Data()

    // The current phrase.
    private(set) var recording = false
    private var history = Data()
    private var voiced = 0, quiet = 0
    private var ducked = false
    private var longestPause = 0
    private var settled = false
    private var finished: Double?

    // Kept after a phrase ends, until the next begins.
    private var spokenFrames = 0
    private var power = 0.0
    var spokenMS: Int { spokenFrames * 20 }

    init(pauseMS: Int = 640, adaptive: Bool = false) {
        self.pauseMS = min(1400, max(400, pauseMS))
        self.adaptive = adaptive
    }

    /// The quiet that ends this phrase.
    var endpointMS: Int {
        // A speaker who already hesitated in this phrase gets more time.
        let usual = adaptive ? min(1400, max(pauseMS, longestPause + 320)) : pauseMS
        guard let finished else { return usual }
        if finished >= Self.sure { return max(200, pauseMS * 3 / 8) }
        return finished < Self.unsure ? max(usual, min(1500, pauseMS * 2)) : usual
    }

    /// How finished the speaker sounded at the pause that just settled.
    mutating func expect(_ probability: Double) { if settled { finished = probability } }

    mutating func feed(_ pcm: Data, replying: Bool) -> [Event] {
        var events: [Event] = []
        pending.append(pcm)
        while pending.count >= Self.frame {
            let frame = pending.prefix(Self.frame)
            history.append(frame)
            let loudness = Self.loudness(frame)
            pending.removeFirst(Self.frame)
            if hears(loudness, replying: replying) {
                if noteSpeech(loudness) { events.append(.continued) }
            } else {
                quiet += 1
                if quiet > 3 { voiced = 0 }
            }
            events += recording ? followPhrase() : awaitPhrase(replying: replying)
        }
        return events
    }

    private static func loudness(_ frame: Data) -> Double {
        frame.withUnsafeBytes { bytes in
            var power: Int64 = 0
            for x in bytes.bindMemory(to: Int16.self) { power += Int64(x) * Int64(x) }
            return sqrt(Double(power) / 320) / 32768
        }
    }

    private mutating func hears(_ loudness: Double, replying: Bool) -> Bool {
        level = max(level * 0.72, min(1, sqrt(loudness * 7)))
        let threshold = max(replying && !recording ? echoFloor : 0.006, min(noise * 3.2, 0.055))
        let speech = loudness > threshold
        if !recording && !speech { noise = 0.96 * noise + 0.04 * loudness }
        return speech
    }

    /// True if this speech withdraws a pause that had settled.
    private mutating func noteSpeech(_ loudness: Double) -> Bool {
        if recording, quiet >= 6 { longestPause = max(longestPause, quiet * 20) }
        if !recording && voiced == 0 { spokenFrames = 0; power = 0 }
        spokenFrames += 1
        power += loudness
        voiced += 1
        quiet = 0
        defer { settled = false; finished = nil }
        return settled
    }

    /// Nobody is speaking yet. Keep a short lead-in so the first word is whole.
    private mutating func awaitPhrase(replying: Bool) -> [Event] {
        var events: [Event] = []
        if history.count > Self.frame * 22 { history.removeFirst(Self.frame) }
        if replying && !ducked && voiced >= 3 { ducked = true; events.append(.duck) }
        if ducked && quiet >= 5 { ducked = false; events.append(.resume) }
        if voiced >= (replying ? 12 : 5) {
            recording = true
            ducked = false
            events.append(.onset)
        }
        return events
    }

    private mutating func followPhrase() -> [Event] {
        if quiet * 20 >= endpointMS || history.count >= Self.phraseLimit {
            defer { endPhrase() }
            return [.phrase(history)]
        }
        // Finished questions can sound open at first. Look once more before waiting longer.
        let secondLook = quiet == Self.settleFrames * 2 && (finished ?? 1) < Self.unsure
        guard quiet == Self.settleFrames || secondLook else { return [] }
        settled = true
        return [.settled(history)]
    }

    private mutating func endPhrase() {
        recording = false
        history = Data()
        voiced = 0
        quiet = 0
        ducked = false
        longestPause = 0
        settled = false
        finished = nil
    }

    /// End early and return the phrase so far, if it is long enough to use.
    mutating func finish() -> Data? {
        let phrase = recording && SpeechPCM.permits(history.count) ? history : nil
        endPhrase()
        pending = Data()
        level = 0
        noise = 0.002
        return phrase
    }

    /// Call after a phrase proves to be the reply itself. Capped below ordinary speech.
    mutating func learnEcho() {
        guard spokenFrames > 0 else { return }
        echoFloor = min(0.04, max(echoFloor, power / Double(spokenFrames) * 1.25))
    }
}
