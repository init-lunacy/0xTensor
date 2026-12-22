import Foundation

/// The only state shared with the system presentation. No names, session
/// identifiers, conversation contents, model prompts or microphone levels.
struct VoicePresence: Codable, Hashable, Sendable {
    enum Phase: String, Codable, CaseIterable, Sendable {
        case phoneTranscription, preparing, listening, hearing, transcribing, thinking, phoneRendering, phonePlayback
        case macRendering, macPlayback, handingBack, ended

        var label: String {
            switch self {
            case .preparing: "Loading iPhone voice"
            case .listening: "Listening"
            case .hearing: "Hearing you"
            case .phoneTranscription: "Transcribing on iPhone"
            case .transcribing: "Transcribing on Mac"
            case .thinking: "Thinking on Mac"
            case .phoneRendering: "Generating voice on iPhone"
            case .phonePlayback: "Playing iPhone voice"
            case .macRendering: "Generating voice on Mac"
            case .macPlayback: "Playing Mac voice"
            case .handingBack: "Switching voice to Mac"
            case .ended: "Voice ended"
            }
        }

        var symbol: String {
            switch self {
            case .listening, .hearing: "mic.fill"
            case .transcribing: "waveform"
            case .thinking, .macRendering, .macPlayback: "macbook"
            case .phoneTranscription, .preparing, .phoneRendering, .phonePlayback: "iphone"
            case .handingBack: "arrow.right.arrow.left"
            case .ended: "checkmark"
            }
        }
    }

    let phase: Phase
    let muted: Bool
    var label: String { muted && phase == .listening ? "Muted" : phase.label }
    var symbol: String { muted && phase == .listening ? "mic.slash.fill" : phase.symbol }
    static let ended = Self(phase: .ended, muted: true)
}

#if os(iOS)
import ActivityKit

struct VoiceAttributes: ActivityAttributes {
    typealias ContentState = VoicePresence
}
#endif
