import ActivityKit
import Foundation

/// One foreground call, one Live Activity. Presentation is optional and
/// never blocks the capture, transport or playback queues.
@MainActor final class VoiceNotice {
    private typealias Call = Activity<VoiceAttributes>
    private var updates: AsyncStream<VoicePresence>.Continuation?
    private var last: VoicePresence?
    private var renewal = ContinuousClock.now

    static func discardOrphans() {
        for old in Call.activities {
            let id = old.id
            Task { await drive(id, updates: AsyncStream { $0.finish() }) }
        }
    }

    func begin(_ state: VoicePresence) {
        end()
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
              let id = try? Call.request(attributes: VoiceAttributes(),
                                         content: Self.content(state), pushType: nil).id else { return }
        let channel = AsyncStream<VoicePresence>.makeStream(bufferingPolicy: .bufferingNewest(1))
        updates = channel.continuation
        last = state
        renewal = .now.advanced(by: .seconds(25))
        Task { await Self.drive(id, updates: channel.stream) }
    }

    func publish(_ state: VoicePresence) {
        guard let updates, last != state || ContinuousClock.now >= renewal else { return }
        last = state
        renewal = .now.advanced(by: .seconds(25))
        updates.yield(state)
    }

    func end() {
        updates?.yield(.ended)
        updates?.finish()
        updates = nil
        last = nil
    }

    private nonisolated static func content(_ state: VoicePresence) -> ActivityContent<VoicePresence> {
        ActivityContent(state: state, staleDate: Date().addingTimeInterval(50))
    }

    private nonisolated static func drive(_ id: String, updates: AsyncStream<VoicePresence>) async {
        guard let activity = Call.activities.first(where: { $0.id == id }) else { return }
        for await next in updates {
            guard next != .ended else { break }
            guard activity.activityState == .active || activity.activityState == .stale else { return }
            await activity.update(content(next))
        }
        await activity.end(ActivityContent(state: .ended, staleDate: nil), dismissalPolicy: .immediate)
    }
}
