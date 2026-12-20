import SwiftUI

/// Times describe waiting for the first answer token, including tool calls.
struct ResponseActivity {
    let turn: Turn

    var waiting: Bool { turn.state == .sending && turn.answer.isEmpty }
    var visible: Bool {
        waiting || !turn.thought.isEmpty || !turn.actions.isEmpty || turn.recall != nil
            || turn.audit != nil
    }
    var title: String {
        if waiting {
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

struct ActivityDisclosure: View {
    let activity: ResponseActivity
    @Binding var expanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        Button {
            withAnimation(reduce ? nil : Motion.travel) { expanded.toggle() }
        } label: {
            HStack(spacing: 8) {
                if activity.waiting {
                    Bloom(size: 19, active: true)
                } else {
                    Image(systemName: "waveform.path").frame(width: 19)
                }
                Text(activity.title).lineLimit(2)
                    .contentTransition(.opacity)
                    .animation(reduce ? nil : Motion.reveal, value: activity.title)
                if activity.waiting {
                    TimelineView(.periodic(from: Date(), by: 1)) { tick in
                        duration(tick.date)
                    }
                } else {
                    duration(.now)
                }
                Image(systemName: "chevron.right").font(.caption2.bold())
                    .rotationEffect(.degrees(expanded ? 90 : 0))
            }
            .font(.callout.weight(.medium)).foregroundStyle(activity.waiting ? Color.iris : .secondary)
            .padding(.vertical, 6).padding(.horizontal, 10)
            .background(Color.iris.opacity(activity.waiting ? 0.08 : 0.035), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(SoftButton(radius: 18))
        .help(expanded ? "Hide response activity" : "Show response activity")
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
    }

    @ViewBuilder private func duration(_ date: Date) -> some View {
        if let label = activity.duration(at: date) {
            Text(label).monospacedDigit().foregroundStyle(.secondary)
                .contentTransition(.numericText())
        }
    }
}
