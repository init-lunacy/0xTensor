import CryptoKit
import Foundation
import Testing

@testable import MaxPlus

@Test func motionBudgetsRespectRefreshPowerAndInference() {
    var budget = MotionBudget(refresh: 120)
    #expect(budget.interval(compact: false, transitioning: true) == 1.0 / 120)
    #expect(budget.interval(compact: true, transitioning: false) == 1.0 / 12)
    budget.generating = true
    #expect(budget.interval(compact: true, transitioning: false) == 1.0 / 8)
    #expect(budget.interval(compact: false, transitioning: false) == 1.0 / 16)
    #expect(budget.interval(compact: false, transitioning: true) == 1.0 / 60)
    budget.constrained = true
    #expect(budget.interval(compact: false, transitioning: true) == 1.0 / 30)
    #expect(budget.interval(compact: false, transitioning: false) == 1.0 / 12)
    budget.refresh = 10
    #expect(budget.interval(compact: false, transitioning: true) == 0.1)
    let reduced = InterfaceMotion(choice: .brisk, systemReduced: true)
    #expect(reduced.unfold == nil && reduced.relocate == nil)
}

@MainActor @Test func sidebarSnapIsMonotonicAndRespectsTheWindow() {
    let widths = (160...320).map { Detent.width(CGFloat($0), home: 222) }
    #expect(widths == widths.sorted())
    #expect(widths.first == 192 && widths.last == 296)
    #expect(Detent.width(226, home: 222) == 222)
    #expect(Detent.width(.nan, home: 222) == 222)
    #expect(Detent.width(195, home: 222) < 195)
}

@MainActor @Test func sentMessagesCannotReplayOnReturnOrAfterLock() {
    let space = ChatMotion()
    let turn = Turn(question: "Example", mode: .local, effort: .auto)
    space.composer = .init(x: 10, y: 20, width: 120, height: 50)
    #expect(space.takeOrigin(for: turn.id, sent: turn.date, now: turn.date) != nil)
    #expect(space.takeOrigin(for: turn.id, sent: turn.date, now: turn.date) == nil)
    space.scrollOffsets[UUID()] = 141
    space.reset()
    #expect(space.composer == .zero && space.scrollOffsets.isEmpty)
    space.composer = .init(x: 10, y: 20, width: 120, height: 50)
    #expect(space.takeOrigin(for: turn.id, sent: turn.date, now: turn.date.addingTimeInterval(1)) == nil)
}

@Test func timedStepsCoalesceDuplicateEventsAndFreezeAtFirstText() throws {
    var turn = Turn(question: "Check", mode: .web, effort: .auto)
    func receive(_ json: String, at time: Double) throws {
        let event = try JSONDecoder().decode(StreamEvent.self, from: Data(json.utf8))
        try event.merge(into: &turn, elapsed: time)
    }
    try receive(#"{"work":"search"}"#, at: 1)
    try receive(#"{"work":"search"}"#, at: 1.5)
    try receive(#"{"work":"reading"}"#, at: 2)
    try receive(#"{"work":"tool"}"#, at: 2.5)
    try receive(
        #"{"activity":"Calculation unavailable · checking another way","work":"thinking"}"#, at: 3)
    try receive(#"{"choices":[{"delta":{"content":"Hello"}}]}"#, at: 3.75)
    try receive(#"{"choices":[{"delta":{"content":" world"}}]}"#, at: 7)
    let finished = try ChatClient.finish(turn, elapsed: 9, purpose: .chat)
    #expect(finished.steps?.compactMap(\.duration) == [1, 0.5, 0.5, 0.75])
    #expect(finished.steps?.map(\.failed) == [false, false, true, false])
    let restored = try JSONDecoder().decode(Turn.self, from: JSONEncoder().encode(finished))
    #expect(restored.steps?.count == 4 && restored.answer == "Hello world")
}

@Test func tracesStayOutOfBenchmarksAndReplayedOlderTurns() throws {
    var turn = Turn(question: "test", mode: .local, effort: .none)
    let event = try JSONDecoder().decode(StreamEvent.self, from: Data(#"{"work":"tool"}"#.utf8))
    try event.merge(into: &turn, elapsed: 0.1, trace: false)
    #expect(turn.steps == nil)
    let old = try JSONDecoder().decode(Turn.self, from: JSONEncoder().encode(turn))
    #expect(old.steps == nil)
    turn.observe(.search, at: .nan)
    #expect(turn.steps == nil)
    turn.observe(.tool, at: 2)
    turn.closeStep(at: 1)
    #expect(turn.steps?.first?.duration == nil)
    turn.state = .failed
    #expect(ReplyStage(ResponseActivity(turn: turn)).motif == .interrupted)
}

#if DEBUG
    @Test func engineEmblemUsesTelemetryOnlyWhenOnline() {
        var stats = EngineStats.preview(.ready)
        stats.memory_pressure = "critical"
        func state(_ phase: Engine.Phase) -> EngineBloomState {
            EngineBloomState(
                EngineStatus(profile: Profile(), phase: phase, stats: stats, owns: false), thinking: true
            )
        }
        #expect(state(.online).pressure && state(.online).thinking)
        #expect(!state(.stopped).pressure && state(.stopped).fill == 0)
        #expect(!state(.loading).thinking && state(.loading).phase.busy)
        stats.weights.released = true
        #expect(!state(.online).thinking && state(.online).fill == 0)
    }

    @MainActor @Test func retryAfterDisconnectKeepsThePartialTranscript() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Workspace(vault: Vault(folder: folder, key: SymmetricKey(size: .bits256)))
        store.library = try await store.vault.load()
        store.locked = false
        store.ready = true
        store.engine.previewReady()
        let turn = Turn(question: "test", mode: .local, effort: .auto, answer: "Partial", state: .failed)
        let original = ThreadRecord(turns: [turn])
        store.library.chats = [original]
        store.select(original.id)
        store.retry(turn)
        #expect(store.current?.id != original.id)
        #expect(store.retrying == store.current?.turns.last?.id)
        store.stop()
        #expect(store.retrying == nil)
        #expect(store.library.chats.last?.turns.last?.answer == "Partial")
        await store.flush()
    }
#endif
