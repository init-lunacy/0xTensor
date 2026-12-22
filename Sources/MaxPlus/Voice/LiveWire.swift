import Foundation

enum LiveVoice: String, CaseIterable, Codable, Sendable {
    case alba, heart, phonon, samantha
    var name: String {
        switch self {
        case .alba: "Pocket TTS · Alba"
        case .heart: "Kokoro · Heart"
        case .phonon: "Phonon 31M"
        case .samantha: "Apple · Samantha"
        }
    }
}

struct LiveRequest: Codable, Sendable {
    enum Action: Codable, Sendable {
        case open(thread: UUID?, last: UUID?, model: String, route: String, voice: LiveVoice)
        case audio(Int)
        case transcript(String)
        case poll(receive: Bool)
        case interrupt
        case end
    }
    let session: UUID
    let action: Action
    // Optional fields let older peers continue exchanging plain PCM.
    var localSpeech: String? = nil
    var receipt: SpeechReceipt? = nil
    // On an interruption, how much of the reply reached the speaker.
    var heardMS: Int? = nil
    // Sound that began over a reply and that this device could not transcribe.
    var overlapped: Bool? = nil
}

struct LivePacket: Codable, Sendable {
    enum Stage: String, Codable { case listening, transcribing, thinking, speaking }
    let session: UUID
    var thread: UUID?
    var stage = Stage.listening
    var heard = ""
    var answer = ""
    var pcm: Data?
    var clause: String?
    var clauseID: UUID?
    var acceptsTranscript: Bool?
    var placementGoal: String?
    var macPressure: Bool?
    var macRTF: Double?
    var renderingOnMac: Bool?
    var macVoice: MacSpeechMode?
    var notice: String?
}

enum MacSpeechMode: String, Codable, Sendable {
    case pack, streamed, compact
}

/// The live player and the silent check use the same limits. During a
/// transfer the first Mac packet can land before any phone buffers drain.
struct SpeechFlow {
    static let phoneBuffers = 5
    let rendering: Bool
    let returning: Bool
    let queued: Int

    var receive: Bool { !rendering && (returning || queued < 3) }
    var intervalMS: Int {
        if returning { return 16 }
        if rendering || queued >= 3 { return 80 }
        return queued == 0 ? 32 : 40
    }
}

/// Acknowledge exactly one sentence. Only a cursor crosses the link. The Mac
/// retains the text and never accepts a synthesis prompt from the client.
struct SpeechReceipt: Codable, Sendable, Equatable {
    enum Outcome: Codable, Sendable, Equatable {
        case complete
        case resume(samples: Int)
    }
    let id: UUID
    let outcome: Outcome
}

/// A v2 turn can fall back to the host once. A v1 peer keeps its original
/// behavior. A v2 phone talking to an old host receives ordinary PCM.
enum SpeechRoute: Equatable {
    case host, handset
    static let legacy = "phonon-31m-en-v1"
    static let capability = "phonon-31m-en-resume-v2"

    static func select(remote: Bool, voice: LiveVoice, offered: String?) -> Self {
        remote && voice == .phonon && (offered == capability || offered == legacy) ? .handset : .host
    }
}

struct LiveFailure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@MainActor protocol LiveTransport: AnyObject {
    func discardUnsentAudio(session: UUID)
    func exchange(_ request: LiveRequest, pcm: Data?) async throws -> LivePacket
    /// Transcribe ahead of the endpoint without starting a turn. Nil means send the audio.
    func anticipate(_ pcm: Data, session: UUID) async -> String?
}

extension LiveTransport {
    // A paired phone never uploads speech before the speaker has finished.
    func anticipate(_ pcm: Data, session: UUID) async -> String? { nil }
}
