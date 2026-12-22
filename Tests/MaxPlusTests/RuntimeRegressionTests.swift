import Foundation
import Testing

@testable import MaxPlus

@Test func processInspectionRejectsAnInvalidPID() throws {
    let identity = try Listener.identity(getpid())
    #expect(!identity.executable.isEmpty)
    #expect(
        identity.cwd
            == URL(filePath: FileManager.default.currentDirectoryPath).resolvingSymlinksInPath().path)
    #expect(throws: AppFailure.self) { try Listener.identity(-1) }
}

@Test func completedEmptyAnswersCostTimeAndNeverCountAsHits() throws {
    let partial = Turn(question: "Question", mode: .local, effort: .auto, thought: "No final text")
    #expect(throws: AppFailure.self) {
        try ChatClient.finish(partial, elapsed: 12, purpose: .chat)
    }
    let failed = try ChatClient.finish(partial, elapsed: 12, purpose: .benchmark)
    #expect(failed.seconds == 12)
    #expect(failed.state == .failed)
    var correct = partial
    correct.answer = "Text"
    #expect(try ChatClient.finish(correct, elapsed: 1, purpose: .benchmark).state != .failed)
}

@Test func firstVisibleAnswerDoesNotCountThinkingOrWidgetMarkup() {
    for text in ["", "  \n", "<think>hidden", "```max-", "  ~~~max-ui\n{}"] {
        #expect(!ChatClient.hasVisibleAnswer(text))
    }
    #expect(ChatClient.hasVisibleAnswer("\n 42"))
    #expect(ChatClient.hasVisibleAnswer("```swift\nlet x = 1"))
}
