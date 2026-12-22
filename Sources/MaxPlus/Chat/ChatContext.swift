import Foundation

/// Snapshot preferences at send time. Web search and memory are mutually
/// exclusive. The memory setting is checked again before saving a new note.
struct ChatContext: Sendable {
    let memory, recall, widgets: Bool
    let search: SearchProvider?

    init(turn: Turn, temporary: Bool, defaults: UserDefaults) {
        memory = !temporary && turn.mode == .local && defaults.bool(forKey: "memory")
        recall = memory && defaults.bool(forKey: "recall")
        widgets = turn.mode == .local && defaults.bool(forKey: "interactiveAnswers")
        let provider = SearchProvider(rawValue: defaults.string(forKey: "searchProvider") ?? "") ?? .exa
        search = turn.mode == .web && provider != .exa ? provider : nil
    }
}
