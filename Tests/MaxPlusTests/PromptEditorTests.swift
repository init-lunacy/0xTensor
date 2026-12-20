import AppKit
import Testing

@testable import MaxPlus

@Test @MainActor func escapeStopsTheReplyWithoutSubmittingOrDiscardingTheDraft() throws {
    let editor = PromptEditor.Editor(frame: NSRect(x: 0, y: 0, width: 400, height: 33))
    editor.string = "My next message"
    var stops = 0
    var sends = 0
    editor.submit = { sends += 1 }
    editor.stopResponse = { stops += 1 }
    let escape = try #require(
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}",
            isARepeat: false, keyCode: 53))
    editor.keyDown(with: escape)
    #expect(stops == 1)
    #expect(sends == 0)
    #expect(editor.string == "My next message")
}
