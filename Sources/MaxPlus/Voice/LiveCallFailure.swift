import Foundation

/// Fixed categories only: never retain an NSError, its userInfo, or call content.
struct LiveCallFailure: Error, Equatable, Sendable {
    enum Stage: String, Sendable {
        case microphone, open, audioSession, voiceProcessing, formatConversion, engineStart
        case input, exchange, synthesis, playbackQueued, playbackCompleted
    }
    enum Side: String, Sendable { case local, unknown }
    enum Category: String, Sendable { case denied, routeChanged, conversion, invalidPacket, unavailable, connection, unknown }
    let stage: Stage
    let side: Side
    let category: Category
    let code: Int?

    init(stage: Stage, side: Side = .local, category: Category = .unknown, code: Int? = nil) {
        self.stage = stage
        self.side = side
        self.category = category
        self.code = code
    }

    static func capture(_ error: Error, at stage: Stage) -> Self {
        if let failure = error as? Self { return failure }
        let value = error as NSError
        // Only documented connection codes; never copy descriptions or userInfo.
        let codes = [NSURLErrorTimedOut, NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost,
                     NSURLErrorNetworkConnectionLost, NSURLErrorNotConnectedToInternet]
        let code = value.domain == NSURLErrorDomain && codes.contains(value.code) ? value.code : nil
        return .init(stage: stage, side: stage == .open || stage == .exchange ? .unknown : .local,
                     category: code == nil ? .unknown : .connection, code: code)
    }

    var recovery: String {
        switch stage {
        case .microphone:
            #if os(iOS)
            return "Allow microphone access for 0xTensor in Settings, then try again."
            #else
            return "In System Settings → Privacy & Security → Microphone, allow 0xTensor."
            #endif
        case .open: return "Could not open the voice session. Try reconnecting."
        case .audioSession: return "Could not activate device audio. Check your audio route and start again."
        case .voiceProcessing: return "Voice processing could not start. Check your audio device and start again."
        case .formatConversion: return "Audio conversion stopped. Check your audio device and start again."
        case .engineStart: return "The audio engine could not start. Check your audio device and start again."
        case .input: return category == .routeChanged ? "Your audio route changed or was interrupted. Start again." : "Audio input stopped. Start again."
        case .exchange: return "The voice exchange stopped. Try reconnecting."
        case .synthesis: return "Voice synthesis stopped. Start again."
        case .playbackQueued, .playbackCompleted: return "Your speaker is unavailable. Check your audio device and start again."
        }
    }
}
