import SwiftUI

/// Times describe waiting for the first answer token, including tool calls.
struct ResponseActivity {
    let turn: Turn

    var waiting: Bool { turn.state == .sending && turn.answer.isEmpty }
    var motif: MatrixMotif {
        if !waiting { return turn.state == .complete ? .success : .settled }
        return turn.work?.mark ?? .thinking
    }
    var visible: Bool {
        waiting || turn.steps?.isEmpty == false || !turn.thought.isEmpty || !turn.actions.isEmpty
            || turn.recall != nil
            || turn.audit != nil
    }
    var title: String {
        if waiting {
            if let work = turn.work {
                if work == .reading, turn.attachments.contains(where: \.pdf) {
                    return "Reading document"
                }
                return work.label
            }
            return turn.actions.last ?? (turn.thought.isEmpty ? "Preparing response" : "Thinking")
        }
        if turn.state == .failed { return "Response interrupted" }
        if turn.state == .stopped { return "Stopped" }
        if !turn.actions.isEmpty {
            return turn.actions.count == 1 ? "1 activity" : "\(turn.actions.count) activities"
        }
        return turn.thought.isEmpty ? "Response details" : "Thought"
    }
    func duration(at now: Date) -> String? {
        let seconds = waiting ? now.timeIntervalSince(turn.date) : turn.firstText
        guard let seconds, seconds.isFinite else { return nil }
        return "\(Int(max(0, min(seconds, 86400))))s"
    }
}

/// Only these values move the status row. Token counts and elapsed time aren't transitions.
struct ReplyStage: Equatable {
    let title: String
    let motif: MatrixMotif
    let active: Bool

    init(_ activity: ResponseActivity) {
        title = activity.title
        motif = [.stopped, .failed].contains(activity.turn.state) ? .interrupted : activity.motif
        active = activity.waiting
    }

    init(title: String, motif: MatrixMotif, active: Bool) {
        self.title = title
        self.motif = motif
        self.active = active
    }
}

struct ActivityDisclosure: View {
    let activity: ResponseActivity
    @Binding var expanded: Bool

    var body: some View {
        ReplyStatus(stage: ReplyStage(activity), expanded: $expanded) {
            ReplyClock(activity: activity)
        }
    }
}

/// A single timer label survives the first token. Pausing the schedule freezes
/// the clock while the view moves into its final position.
private struct ReplyClock: View {
    let activity: ResponseActivity
    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: !activity.waiting)) { tick in
            if let label = activity.duration(at: tick.date) {
                Text(label).monospacedDigit().contentTransition(.identity)
            }
        }
    }
}
