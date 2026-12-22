import Foundation
import Observation

/// Public surfaces accept category and progress only; never pass document or conversation content.
enum PresenceCategory: String, CaseIterable, Sendable {
    case chat, setup, catalog
    var label: String {
        switch self {
        case .chat: "Response"
        case .setup: "Setup"
        case .catalog: "Model download"
        }
    }
    var activeLabel: String {
        switch self {
        case .chat: "Thinking"
        case .setup: "Setting up"
        case .catalog: "Downloading model"
        }
    }
    var symbol: String {
        switch self {
        case .chat: "sparkles"
        case .setup, .catalog: "arrow.down.circle"
        }
    }
    var notificationKey: String { "presenceNotify." + rawValue }
}

enum PresenceOutcome: String, CaseIterable, Sendable { case succeeded, failed, cancelled }
struct PresenceActivity: Identifiable, Equatable, Sendable {
    let id: UUID
    let category: PresenceCategory
    var notificationBody: String { label + ". Open 0xTensor to continue." }
    var progress: Double?
    var outcome: PresenceOutcome?
    var answering = false
    var label: String {
        switch outcome {
        case .succeeded: category.label + " complete"
        case .failed: category.label + " needs attention"
        case .cancelled: category.label + " stopped"
        case nil: answering ? "Responding" : category.activeLabel
        }
    }
    var symbol: String {
        switch outcome {
        case .succeeded: "checkmark.circle.fill"
        case .failed: "exclamationmark.circle.fill"
        case .cancelled: "stop.circle"
        case nil: answering ? "text.alignleft" : category.symbol
        }
    }
}

@MainActor @Observable final class PresenceCenter {
    private(set) var activities: [PresenceActivity] = []
    private(set) var completion: PresenceActivity?
    // UUIDs are kept for the app session: a late callback must never produce a second completion.
    @ObservationIgnored private var seen: Set<UUID> = []
    var current: PresenceActivity? { activities.last ?? completion }
    var waitingForReply: Bool { activities.contains { $0.category == .chat && !$0.answering } }
    func begin(id: UUID, category: PresenceCategory) {
        guard seen.insert(id).inserted else { return }
        completion = nil
        activities.append(PresenceActivity(id: id, category: category))
    }
    /// Only a phase change crosses this boundary. No token or prompt reaches the public display.
    func answerStarted(id: UUID) {
        guard let index = activities.firstIndex(where: { $0.id == id && $0.category == .chat }),
            !activities[index].answering
        else { return }
        activities[index].answering = true
    }
    func update(id: UUID, progress: Double?) {
        guard let index = activities.firstIndex(where: { $0.id == id }) else { return }
        activities[index].progress = progress.flatMap { $0.isFinite ? min(1, max(0, $0)) : nil }
    }
    func update(category: PresenceCategory, progress: Double?) {
        guard let id = activities.last(where: { $0.category == category })?.id else { return }
        update(id: id, progress: progress)
    }
    func finish(id: UUID, outcome: PresenceOutcome) {
        guard let index = activities.firstIndex(where: { $0.id == id }) else { return }
        var event = activities.remove(at: index)
        event.outcome = outcome
        if outcome == .succeeded { event.progress = 1 }
        completion = event
    }
    func clearCompletion(id: UUID) {
        if completion?.id == id { completion = nil }
    }
}

/// Pure decision boundary, shared by the delivery path and tests.
enum PresenceNotificationPolicy {
    static func shouldDeliver(
        outcome: PresenceOutcome?, optedIn: Bool, appActive: Bool, locked: Bool,
        sessionActive: Bool, authorized: Bool
    ) -> Bool {
        optedIn && !appActive && !locked && sessionActive && authorized
            && (outcome == .succeeded || outcome == .failed)
    }
}
