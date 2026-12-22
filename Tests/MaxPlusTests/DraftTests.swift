import CryptoKit
import Foundation
import Testing
@testable import MaxPlus

@Test func localDraftRecoveryRequiresMatchingKeyAndReceipt() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = DraftFile(url: folder.appending(path: "pair"), key: SymmetricKey(size: .bits256))
    var book = try file.load()
    let id = UUID(), target = UUID()
    let text = "Unsent 🪷\nnew line and edits"
    book.change(target, text)
    book.pending = .init(id: id, source: target, text: text)
    book.partial[book.scratch] = "interrupted"
    try file.save(book)
    #expect(try file.load() == book)
    let bytes = try Data(contentsOf: file.url)
    #expect(bytes.range(of: Data(text.utf8)) == nil)
    #expect(throws: (any Error).self) { try DraftFile(url: file.url, key: SymmetricKey(size: .bits256)).load() }
    let result21 = !book.confirm(UUID(), thread: target)
    #expect(result21)
    let result22 = !book.confirm(id, thread: UUID())
    #expect(result22)
    var same = book
    let result24 = same.confirm(id, thread: target)
    #expect(result24)
    #expect(same.texts[target] == nil)
    book.change(target, text + " more")
    let result27 = book.confirm(id, thread: target)
    #expect(result27)
    let result28 = !book.confirm(id, thread: target)
    #expect(result28)
    #expect(book.texts[target] == text + " more")
    #expect(book.partial[book.scratch] == "interrupted")
    try Data(bytes.dropLast()).write(to: file.url)
    #expect(throws: (any Error).self) { try file.load() }
}

@Test func lateSpeechPreservesEditsAndTargetsOnlyOriginalDraft() throws {
    var book = PhoneDrafts()
    let destination = UUID()
    book.change(destination, "Meet tomorrow")
    book.change(book.scratch, "different chat")
    book.partial[destination] = "at"
    book.insertTranscript("at noon", in: destination, prefix: "Meet ")
    #expect(book.texts[destination] == "Meet at noon tomorrow")
    #expect(book.texts[book.scratch] == "different chat")
    #expect(book.partial.isEmpty)
    book.insertTranscript("🪷", in: destination, prefix: "replaced caret context")
    #expect(book.texts[destination] == "Meet at noon tomorrow 🪷")
    book.pending = .init(id: UUID(), source: destination, text: "earlier attempt")
    book.missingReceipt()
    #expect(book.previous?[destination] == "earlier attempt")
    #expect(book.texts[destination] == "Meet at noon tomorrow 🪷")
    #expect(book.pending == nil)
}

@Test func localVocabularyNeverCascadesOrExpandsPartialWords() {
    let terms = ["max": "Max", "max plus": "Max Plus", "zero x": "0x", "0x": "other", "a+b": "$&"]
    #expect(LocalEdits.suggest("max plus · maximum · zero x · a+b", terms: terms) == "Max Plus · maximum · 0x · $&")
}

@Test func automaticPlacementNeedsConsentAndCapacity() {
    func plan(_ goal: VoicePlacement.Goal = .automatic, _ memory: Int = 3000, hot: Bool = false,
              pressure: Bool = false, nano: Bool = true, rtf: Double? = nil) -> VoicePlacement {
        .choose(goal: goal, headroomMiB: memory, constrained: hot, macPressure: pressure,
                nano: nano, phonon: true, phoneRTF: rtf, macRTF: 0.25)
    }
    let mac = VoicePlacement(input: false, output: false)
    let phone = VoicePlacement(input: true, output: true)
    let voice = VoicePlacement(input: false, output: true)
    #expect(plan() == phone)
    #expect(plan(.mac) == mac)
    #expect(plan(.conserve) == mac)
    #expect(plan(.conserve, pressure: true) == phone)
    #expect(plan(.responsive, 3000, hot: true) == mac)
    #expect(plan(.automatic, 300) == mac)
    #expect(plan(.automatic, 800) == voice)
    #expect(plan(nano: false) == voice)
    #expect(plan(.responsive, rtf: 0.28) == voice)
    #expect(plan(.automatic, rtf: 0.28) == phone)
    var times = VoicePlacement.Timing()
    times.record(seconds: 0.1, bytes: 32000)
    times.record(seconds: 7, bytes: 32000)
    #expect(times.median == nil)
    times.record(seconds: 0.4, bytes: 64000)
    #expect(times.median == 0.2)
}
