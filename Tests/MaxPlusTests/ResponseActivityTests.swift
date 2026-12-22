import Foundation
import Testing

@testable import MaxPlus

@Test func responseActivityFollowsRealEvents() {
    var turn = Turn(question: "Test", mode: .local, effort: .auto)
    #expect(ResponseActivity(turn: turn).duration(at: turn.date.addingTimeInterval(-1)) == "0s")
    turn.thought = "Working"
    #expect(ResponseActivity(turn: turn).title == "Thinking")
    turn.actions = ["Reading a page"]
    #expect(ResponseActivity(turn: turn).title == "Reading a page")
    turn.answer = "Done"
    turn.firstText = 4.8
    turn.seconds = 90
    turn.state = .complete
    let status = ResponseActivity(turn: turn)
    #expect(status.visible && !status.waiting)
    #expect(status.duration(at: .distantFuture) == "4s")
}

@Test func responseActivityRecoveryKeepsPartialAnswer() {
    var turn = Turn(question: "Test", mode: .local, effort: .auto)
    turn.answer = "Partial"
    var library = Library(chats: [ThreadRecord(turns: [turn])])
    library.recover()
    let recovered = library.chats[0].turns[0]
    #expect(recovered.state == .stopped && recovered.issue != nil)
    #expect(recovered.answer == turn.answer)
    #expect(!ResponseActivity(turn: recovered).waiting)
}

@Test func replyStageOnlyChangesAtMeaningfulBoundaries() {
    var turn = Turn(question: "Test", mode: .web, effort: .auto)
    func stage() -> ReplyStage { ReplyStage(ResponseActivity(turn: turn)) }
    turn.work = .search
    let searching = stage()
    turn.actions.append("Searching")
    turn.thought = "Reviewing evidence"
    turn.tokens = 12
    #expect(searching == stage())
    turn.work = .reading
    #expect(searching != stage())
    #expect(stage().active && stage().motif == .reading)
    turn.firstText = 2.9
    turn.answer = "First"
    let streaming = stage()
    #expect(!streaming.active && streaming.motif == .settled)
    turn.answer += " tokens"
    turn.seconds = 7
    #expect(streaming == stage())
    turn.state = .complete
    #expect(stage().motif == .success && stage().title == streaming.title)
    #expect(ResponseActivity(turn: turn).duration(at: .now) == "2s")
}

@Test func detailFreeRepliesRetireTheRowAndFailuresNeverLookSuccessful() {
    var turn = Turn(question: "Test", mode: .local, effort: .none)
    #expect(ResponseActivity(turn: turn).visible)
    turn.answer = "Ready"
    #expect(!ResponseActivity(turn: turn).visible)
    turn.actions = ["Ran a calculation"]
    for state in [Turn.State.stopped, .failed] {
        turn.state = state
        let status = ResponseActivity(turn: turn)
        #expect(status.visible)
        #expect(!ReplyStage(status).active && status.motif == .settled)
    }
    let reduced = InterfaceMotion(choice: .brisk, systemReduced: true)
    #expect(reduced.replyRoll == nil && reduced.replyFold == nil)
}
