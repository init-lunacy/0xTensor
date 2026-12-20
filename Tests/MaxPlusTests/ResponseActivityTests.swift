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
