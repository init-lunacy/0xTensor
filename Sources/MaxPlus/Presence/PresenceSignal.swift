import Foundation

/// This state deliberately contains no prompt, response, transcript, filename or model path.
enum PresenceState: String, Equatable, CaseIterable {
    case idle, generating, listening, speaking, voice
    var label: String {
        switch self {
        case .idle: "Use engine"
        case .generating: PresenceCategory.chat.activeLabel
        case .listening: "Listening"
        case .speaking: "Speaking"
        case .voice: "Voice ready"
        }
    }
    var symbol: String {
        switch self {
        case .idle: "sparkle"
        case .generating: PresenceCategory.chat.symbol
        case .listening: "mic.fill"
        case .speaking: "waveform"
        case .voice: "headphones"
        }
    }
    var animates: Bool { self != .idle && self != .voice }
    @MainActor static func read(_ store: Workspace) -> Self {
        guard !store.locked else { return .idle }
        if store.voice.listening { return .listening }
        if store.voice.speaking { return .speaking }
        if store.engine.status.state.busy { return .idle }
        if store.busy { return .generating }
        if store.voice.active { return .voice }
        return .idle
    }
}

/// Privacy and activity precedence are shared by the menu bar, menu and display panel.
/// An unrelated download never changes the engine's health.
struct PresenceSignal: Equatable {
    let ready: Bool
    let motif: MatrixMotif?
    let label: String
    let compactLabel: String
    let symbol: String
    let animates: Bool
    let thinking: Bool
    let showsPanel: Bool
    let progress: Double?

    init(state: PresenceState, activity: PresenceActivity?, engine: EngineStatus.State, locked: Bool) {
        ready = !locked && state == .idle && engine == .ready
            && (activity == nil || activity?.outcome == .cancelled)
        if locked {
            motif = nil
            thinking = false
            label = "Locked"
            compactLabel = "Locked"
            symbol = "lock.fill"
            animates = false
            showsPanel = false
            progress = nil
        } else if let activity, activity.outcome != .cancelled {
            thinking = activity.category == .chat && activity.outcome == nil && !activity.answering
            if let outcome = activity.outcome {
                motif = outcome == .succeeded ? .success : nil
            } else {
                switch activity.category {
                case .chat: motif = activity.answering ? nil : .thinking
                case .catalog, .setup: motif = activity.progress == nil ? .loading : .download
                }
            }
            label = activity.label
            compactLabel = activity.outcome == .failed
                ? (activity.category == .catalog ? "Download failed" : activity.category.label + " failed")
                : activity.label
            symbol = activity.symbol
            animates = activity.outcome == nil && !activity.answering
            showsPanel = true
            progress = animates ? activity.progress : nil
        } else if state == .idle {
            thinking = false
            motif = engine.busy ? .loading : nil
            label = engine.label
            compactLabel = engine.label
            symbol = engine.symbol
            animates = engine.busy
            showsPanel = engine.busy || engine == .failed
            progress = nil
        } else {
            switch state {
            case .generating: motif = .thinking
            case .listening, .speaking: motif = .voice
            case .idle, .voice: motif = nil
            }
            thinking = state == .generating
            label = state.label
            compactLabel = state.label
            symbol = state.symbol
            animates = state.animates
            showsPanel = state != .voice
            progress = nil
        }
    }

    @MainActor static func read(_ store: Workspace) -> Self {
        Self(
            state: PresenceState.read(store), activity: store.presence.current,
            engine: store.engine.status.state, locked: store.locked)
    }
}
