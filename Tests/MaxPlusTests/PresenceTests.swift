import Foundation
import Testing
@testable import MaxPlus

@MainActor @Test func PresenceLifecycleKeepsRealOutcomesAndDeduplicates() {
    let center = PresenceCenter()
    let id = UUID()
    center.finish(id: id, outcome: .succeeded)
    #expect(center.completion == nil)
    center.begin(id: id, category: .chat)
    center.begin(id: id, category: .chat)
    #expect(center.activities.count == 1)
    center.finish(id: id, outcome: .failed)
    center.finish(id: id, outcome: .succeeded)
    #expect(center.completion?.outcome == .failed)
    center.begin(id: id, category: .chat)
    #expect(center.activities.isEmpty)
    center.clearCompletion(id: UUID())
    #expect(center.completion != nil)
    center.clearCompletion(id: id)
    #expect(center.current == nil)
}

@MainActor @Test func PresenceProgressIsBoundedAndCompletionDoesNotHideOtherWork() {
    let center = PresenceCenter()
    let setup = UUID(), chat = UUID()
    center.begin(id: setup, category: .setup)
    center.update(id: setup, progress: .nan)
    #expect(center.current?.progress == nil)
    center.update(id: setup, progress: -1)
    #expect(center.current?.progress == 0)
    center.update(category: .setup, progress: 2)
    #expect(center.current?.progress == 1)
    center.begin(id: chat, category: .chat)
    center.finish(id: chat, outcome: .cancelled)
    #expect(center.current?.id == setup)
    #expect(center.completion?.outcome == .cancelled)
    center.finish(id: setup, outcome: .succeeded)
    #expect(center.current?.progress == 1)
}

@Test func PresenceNotificationRequiresEveryPrivacyAndOptInGate() {
    func decision(_ outcome: PresenceOutcome? = .succeeded, optIn: Bool = true,
                  active: Bool = false, locked: Bool = false, session: Bool = true,
                  authorized: Bool = true) -> Bool {
        PresenceNotificationPolicy.shouldDeliver(outcome: outcome, optedIn: optIn,
            appActive: active, locked: locked, sessionActive: session, authorized: authorized)
    }
    #expect(decision())
    #expect(decision(.failed))
    #expect(!decision(.cancelled))
    #expect(!decision(nil))
    #expect(!decision(optIn: false))
    #expect(!decision(active: true))
    #expect(!decision(locked: true))
    #expect(!decision(session: false))
    #expect(!decision(authorized: false))
}
