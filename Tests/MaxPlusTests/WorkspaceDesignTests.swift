import Foundation
import Testing

@testable import MaxPlus

@Test func pinnedOrderDoesNotRewriteHistory() throws {
    let a = ThreadRecord(title: "Older", updated: .distantPast, pinned: true)
    let b = ThreadRecord(title: "Recent", pinned: true)
    let c = ThreadRecord(title: "Ordinary")
    var library = Library(chats: [a, b, c])
    let inserted = library.placePin(c.id, near: b.id, after: true)
    #expect(inserted)
    let rejectedSelfDrop = !library.placePin(a.id, near: a.id, after: false)
    #expect(rejectedSelfDrop)
    let rejectedUnknown = !library.placePin(UUID(), near: b.id, after: false)
    #expect(rejectedUnknown)
    let restored = try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(library))
    let section = HistorySection.sections(restored.chats, query: "", filter: .pinned)
    #expect(section.first?.chats.map(\.id) == [b.id, c.id, a.id])
    #expect(restored.chats.map(\.updated) == [a.updated, b.updated, c.updated])
    let moved = library.placePin(a.id, near: b.id, after: false)
    #expect(moved)
    #expect(library.chats.first?.pinOrder == 0)
    let legacy = try JSONDecoder().decode(ThreadRecord.self, from: JSONEncoder().encode(a))
    #expect(legacy.pinOrder == nil)
}

@Test func sidebarExcerptIsBoundedAndRespectsTheTitle() {
    let answer = String(repeating: "abc ", count: 200) + "Cache\nhit"
    let turn = Turn(question: "Question", mode: .local, effort: .auto, answer: answer)
    let chat = ThreadRecord(title: "Test", turns: [turn])
    #expect(chat.matchExcerpt("cache")?.contains("Cache hit") == true)
    #expect((chat.matchExcerpt("abc")?.count ?? 500) <= 97)
    #expect(chat.matchExcerpt("TEST") == nil)
}

@Test func equationsPreserveCodeAndIncompleteDelimiters() {
    let code = "~~~text\n$$x$$\n~~~"
    #expect(DisplayMath.markdown(code) == code)
    #expect(DisplayMath.markdown("$$x") == "$$x")
    #expect(DisplayMath.markdown("cost $10 and $20") == "cost $10 and $20")
    #expect(DisplayMath.markdown("$$x^2$$") == "~~~math\nx^2\n~~~")
    #expect(DisplayMath.markdown("\\[\na+b\n\\]").contains("~~~math"))
    #expect(DisplayMath.markdown("$$\n~~~max-ui\n{}\n~~~\n$$").contains("~~~max-ui"))
}



@Test func localBudgetAndReadableErrorAreBounded() {
    #expect(ModelFit.estimatedMemory(bytes: 12 << 30, splash: true) == 16 << 30)
    #expect(ModelFit.estimatedMemory(bytes: .max, splash: false) == .max)
    let event = PresenceActivity(id: UUID(), category: .catalog, outcome: .failed)
    let signal = PresenceSignal(state: .idle, activity: event, engine: .ready, locked: false)
    #expect(signal.compactLabel == "Download failed")
    #expect(!signal.ready)
    let locked = PresenceSignal(state: .idle, activity: event, engine: .ready, locked: true)
    #expect(locked.compactLabel == "Locked")
    #expect(InterfaceTheme(increasedContrast: true).border != InterfaceTheme().border)
}

@Test func proseAndTableFastPathPreservesExactInput() {
    let source = "| α | β |\r\n|---|---|\r\n| 1 | 2 |\n\n"
    let stream = WidgetStream(source, streaming: true)
    #expect(stream.markdown == source)
    #expect(stream.blocks.isEmpty && !stream.writingCode)
    #expect(WidgetStream("~~~swift\nlet x = 1", streaming: true).writingCode)
}
