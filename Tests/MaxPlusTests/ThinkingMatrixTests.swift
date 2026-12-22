import Foundation
import Testing

@testable import MaxPlus

private func inkLevels(_ size: ThinkingPattern.Size, at phase: Double) -> [Int] {
    var levels: [Int] = []
    ThinkingPattern.sample(size: size, phase: phase) { _, _, level in levels.append(level) }
    return levels
}

@Test func thinkingAnimationLoopsAndItsSettledMarkIsStatic() {
    for size in [ThinkingPattern.Size.inline, .compact] {
        let start = inkLevels(size, at: 0)
        #expect(start == inkLevels(size, at: 1))
        #expect(start != inkLevels(size, at: 0.5))
        for i in 0..<90 {
            let levels = inkLevels(size, at: Double(i) / 90)
            #expect(levels.count == size.columns * size.rows)
            #expect(levels.allSatisfy { (0...7).contains($0) })
            #expect(levels[levels.count / 2] >= 6)
        }
    }
    #expect(inkLevels(.settled, at: 0) == inkLevels(.settled, at: 0.72))
}

@Test func thinkingMotionHonorsSystemAndInAppChoices() {
    let date = Date(timeIntervalSinceReferenceDate: 0.9)
    let normal = InterfaceMotion(choice: .automatic, systemReduced: false)
    #expect(abs(normal.thinkingPhase(at: date) - 0.25) < 0.00001)
    #expect(InterfaceMotion(choice: .brisk, systemReduced: false).thinkingPeriod < normal.thinkingPeriod)
    #expect(InterfaceMotion(choice: .reduced, systemReduced: false).thinkingPhase(at: date) == 0)
    #expect(InterfaceMotion(choice: .brisk, systemReduced: true).thinkingPhase(at: date) == 0)
}

@MainActor @Test func firstAnswerRetiresThinkingWithoutFinishingTheReply() throws {
    let center = PresenceCenter()
    let chat = UUID()
    func signal(locked: Bool = false) -> PresenceSignal {
        PresenceSignal(state: .idle, activity: center.current, engine: .ready, locked: locked)
    }
    center.begin(id: chat, category: .chat)
    #expect(center.waitingForReply)
    #expect(signal().thinking)
    #expect(!signal(locked: true).thinking)
    center.answerStarted(id: UUID())
    #expect(signal().thinking)
    center.answerStarted(id: chat)
    center.answerStarted(id: chat)
    #expect(!center.waitingForReply)
    #expect(!signal().thinking && signal().showsPanel)
    #expect(signal().label == "Responding")
    #expect(center.completion == nil)
    center.finish(id: chat, outcome: .succeeded)
    #expect(!signal().thinking && signal().label == "Response complete")
    center.answerStarted(id: chat)
    #expect(center.completion?.outcome == .succeeded)
}

@MainActor @Test func otherActivitiesCannotInheritTheThinkingIndicator() {
    let center = PresenceCenter()
    for category in PresenceCategory.allCases where category != .chat {
        let id = UUID()
        center.begin(id: id, category: category)
        center.answerStarted(id: id)
        let signal = PresenceSignal(
            state: .generating, activity: center.current, engine: .ready, locked: false)
        #expect(!signal.thinking)
        #expect(signal.label == category.activeLabel)
        center.finish(id: id, outcome: .succeeded)
    }
    for outcome in [PresenceOutcome.failed, .cancelled] {
        let chat = UUID()
        center.begin(id: chat, category: .chat)
        center.finish(id: chat, outcome: outcome)
        #expect(!center.waitingForReply)
        #expect(
            !PresenceSignal(state: .idle, activity: center.current, engine: .ready, locked: false)
                .thinking)
    }
}
