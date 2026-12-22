import Foundation

/// Takes 20 ms windows after echo cancellation. All timing uses the sample clock.
struct TurnDetector {
    enum Event: Equatable { case duck, resume, onset, phrase(Data) }
    static let frame = 640
    private var pending = Data()
    private var history = Data()
    private var noise = 0.002
    private var voiced = 0
    private var quiet = 0
    private(set) var recording = false
    private(set) var level = 0.0
    private var ducked = false
    var pauseMS = 640
    private let adaptive: Bool
    private var longestPause = 0
    // A speaker who already hesitated in this phrase gets more time.
    // An isolated impulse does not shorten the next turn.
    var endpointMS: Int {
        adaptive ? min(1400, max(pauseMS, longestPause + 320)) : pauseMS
    }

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
            let threshold = max(replying && !recording ? 0.012 : 0.006, min(noise * 3.2, 0.055))
            let speech = rms > threshold
            if !recording && !speech { noise = 0.96 * noise + 0.04 * rms }
            history.append(frame)
            pending.removeFirst(Self.frame)
            if speech {
                if recording, quiet >= 6 { longestPause = max(longestPause, quiet * 20) }
                voiced += 1
                quiet = 0
            } else {
                quiet += 1
                if quiet > 3 { voiced = 0 }
            }
            if !recording {
                if history.count > Self.frame * 22 { history.removeFirst(Self.frame) }
                if replying && !ducked && voiced >= 3 { ducked = true; events.append(.duck) }
                if ducked && quiet >= 5 { ducked = false; events.append(.resume) }
                if voiced >= (replying ? 9 : 5) {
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
                longestPause = 0
            }
        }
        return events
    }

    mutating func finish() -> Data? {
        let phrase = recording && SpeechPCM.permits(history.count) ? history : nil
        self = TurnDetector(pauseMS: pauseMS, adaptive: adaptive)
        return phrase
    }

    init(pauseMS: Int = 640, adaptive: Bool = false) {
        self.pauseMS = min(1400, max(400, pauseMS))
        self.adaptive = adaptive
    }
}
