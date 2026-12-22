import CryptoKit
import Foundation
import Testing

@testable import MaxPlus

private func place() -> URL {
    URL.temporaryDirectory.appending(
        path: "MaxPlus-tests-" + UUID().uuidString, directoryHint: .isDirectory)
}

@Test func archiveEncryptionRecoveryAndGC() async throws {
    let dir = place()
    defer { try? FileManager.default.removeItem(at: dir) }
    let key = SymmetricKey(size: .bits256)
    let vault = Vault(folder: dir, key: key)
    var archive = try await vault.load()
    let file = Attachment(name: "private.png", mime: "image/png", bytes: 6)
    let upload = Upload(file: file, data: Data("secret".utf8))
    archive.chats = [
        ThreadRecord(
            title: "Confidential example",
            turns: [Turn(question: "sensitive", attachments: [file], mode: .local, effort: .auto)])
    ]
    try await vault.save(archive, adding: [upload])
    let restored = Vault(folder: dir, key: key)
    let copy = try await restored.load()
    #expect(copy.chats.first?.turns.first?.state == .stopped)
    #expect(try await restored.data(for: file.id) == upload.data)
    let index = dir.appending(path: "Library.v1")
    var bytes = try Data(contentsOf: index)
    #expect(bytes.range(of: Data("sensitive".utf8)) == nil)
    let other = Vault(folder: dir, key: SymmetricKey(size: .bits256))
    await #expect(throws: (any Error).self) { _ = try await other.load() }
    await #expect(throws: (any Error).self) { try await other.save(Library()) }
    #expect(try Data(contentsOf: index) == bytes)
    try await restored.save(Library())
    await #expect(throws: (any Error).self) { _ = try await restored.data(for: file.id) }
    bytes[9] ^= 1
    try bytes.write(to: index)
    await #expect(throws: (any Error).self) { _ = try await Vault(folder: dir, key: key).load() }
}

@Test func wireFormatAndContext() async throws {
    let vault = Vault(folder: place(), key: SymmetricKey(size: .bits256))
    let pdf = Attachment(name: "sample.pdf", mime: "application/pdf", bytes: 1)
    let image = Attachment(name: "pic.png", mime: "image/png", bytes: 1)
    let previous = Turn(
        question: "Before", mode: .local, effort: .low, answer: "First", thought: "should-never-be-sent",
        state: .complete)
    let partial = Turn(question: "discard", mode: .local, effort: .auto, state: .stopped)
    for mode in ChatMode.allCases {
        for effort in Effort.allCases {
            let turn = Turn(
                question: "Read this", attachments: [pdf, image], mode: mode, effort: effort)
            let request = RequestPlan(
                turns: [previous, partial], current: turn, notes: ["only-local"],
                recall: ["past question"], temporary: [pdf.id: Data([1]), image.id: Data([2])])
            let data = try await request.encoded(using: vault)
            let obj = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let messages = try #require(obj["messages"] as? [[String: Any]])
            #expect(messages.count == 3)
            #expect((obj["mode"] as? String) == mode.rawValue)
            #expect((obj["reasoning_effort"] as? String) == (effort == .auto ? nil : effort.rawValue))
            #expect((obj["memory"] != nil) == (mode == .local))
            let text = String(decoding: data, as: UTF8.self)
            #expect(!text.contains("should-never-be-sent"))
            #expect(!text.contains("discard"))
            #expect(text.contains("data:image/png;base64,Ag=="))
            #expect(text.contains("data:application/pdf;base64,AQ=="))
        }
    }
}

@Test func eventParsing() throws {
    var reply = Turn(question: "Test", mode: .web, effort: .auto)
    for packet in [
        #"{"route":"high","adaptive":true}"#,
        #"{"recall":{"notes":2,"snippets":1}}"#,
        #"{"activity":"Reviewing sources","sources":[{"url":"https://example.org","opened":true}]}"#,
        #"{"choices":[{"delta":{"reasoning_content":"planning"}}]}"#,
        #"{"choices":[{"delta":{"content":"Hello"}}]}"#,
        #"{"choices":[{"delta":{"content":" there"}}],"metrics":{"request_latency":{"stream_tokens_per_second":91.2}},"usage":{"completion_tokens":30}}"#,
    ] {
        try JSONDecoder().decode(StreamEvent.self, from: Data(packet.utf8)).merge(
            into: &reply, elapsed: 1)
    }
    #expect(reply.answer == "Hello there")
    #expect(reply.thought == "planning")
    #expect(reply.speed == 91.2)
    #expect(reply.firstText == 1)
    #expect(reply.sources.first?.link?.host == "example.org")
    #expect(reply.actions.count == 1)
    #expect(reply.recall?.notes == 2)
    #expect(reply.tokens == 30)
    let failure = try JSONDecoder().decode(
        StreamEvent.self, from: Data(#"{"error":{"message":"Stopped"}}"#.utf8))
    #expect(throws: AppFailure.self) { try failure.merge(into: &reply, elapsed: 3) }
}

@Test func privacyBoundaries() throws {
    for url in [
        "file:///etc/hosts", "javascript:alert(1)", "http://user:password@example.com", "http://",
        "data:text/plain,1",
    ] { #expect(Source(url: url).link == nil) }
    #expect(MemoryPolicy.explicitNote("Remember that I prefer Swift") == "I prefer Swift")
    for q in [
        "Remember that my password is secret", "She said remember that I like cats",
        "Remember that https://example.com", "Remember that my token is 123456789",
        "Remember that this is true?",
    ] { #expect(MemoryPolicy.explicitNote(q) == nil) }
    #expect(throws: AppFailure.self) { _ = try FileLoader.validate(Data("fake".utf8), name: "fake.pdf") }
}
@Test @MainActor func temporaryChatAndHistory() async throws {
    let dir = place()
    defer { try? FileManager.default.removeItem(at: dir) }
    let vault = Vault(folder: dir, key: SymmetricKey(size: .bits256))
    let app = Workspace(vault: vault)
    app.library = try await vault.load()
    app.ready = true
    let chat = ThreadRecord(title: "Example")
    app.library.chats = [chat]
    app.select(chat.id)
    app.draft.text = "draft"
    app.toggleTemporary()
    app.draft.text = "private"
    app.rename(chat.id, title: "Work")
    app.pin(chat.id)
    await app.flush()
    let restored = try await vault.load()
    #expect(restored.chats.count == 1)
    #expect(restored.chats.first?.title == "Work")
    #expect(restored.chats.first?.pinned == true)
    app.toggleTemporary()
    app.select(chat.id)
    #expect(app.draft.text == "draft")
    app.remove(chat.id)
    await app.flush()
    #expect(try await vault.load().chats.isEmpty)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["MAXPLUS_LIVE"] == "1"))
func liveService() async throws {
    let folder = try #require(ProcessInfo.processInfo.environment["MAXPLUS_SERVICE"])
    let root = URL(filePath: folder)
    try Listener.verify(at: root)
    try await Listener.confirm()
    let stats = try await EngineStats.read()
    #expect(stats.maximum_context_tokens == 65536)
    let v = Vault(folder: place(), key: SymmetricKey(size: .bits256))
    let fixtures = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Resources/Fixtures")
    let prompts = [
        ("Use calculate to multiply 814 by 27. Reply only with the integer.", "", "21978", "Calculator"),
        (
            "Use Python to calculate sum(i*i for i in range(1,11)). Reply with the integer only.", "",
            "385", "Python"
        ),
        ("Use SymPy to solve 3*x - 39 = 0. Give only the numerical value of x.", "", "13", "SymPy"),
        ("What color is the square? Give only the color in English.", "shape.png", "blue", ""),
        ("Return only the reference identifier, including letters.", "reference.pdf", "vx-6298", ""),
    ]
    for (q, file, expected, tool) in prompts {
        var turn = Turn(question: q, mode: .local, effort: .auto)
        var media = [UUID: Data]()
        if !file.isEmpty {
            let upload = try FileLoader.load(fixtures.appending(path: file))
            turn.attachments = [upload.file]
            media[upload.id] = upload.data
        }
        let result = try await ChatClient.generate(
            RequestPlan(turns: [], current: turn, temporary: media), vault: v, root: root
        ) { _ in }
        #expect(result.answer.lowercased().contains(expected))
        if !tool.isEmpty { #expect(result.actions.contains { $0.hasPrefix(tool) }) }
        #expect(result.state == .complete)
    }
}

#if DEBUG
    @Test @MainActor func stopRetryAndLockPreserveTheOriginal() async throws {
        let dir = place()
        defer { try? FileManager.default.removeItem(at: dir) }
        let vault = Vault(folder: dir, key: SymmetricKey(size: .bits256))
        let app = Workspace(vault: vault)
        app.library = try await vault.load()
        app.locked = false
        app.ready = true
        app.engine.previewReady()
        let original = Turn(
            question: "A test question", mode: .local, effort: .auto,
            answer: "Keep this", state: .complete)
        let chat = ThreadRecord(title: "Original", turns: [original])
        app.library.chats = [chat]
        app.select(chat.id)

        // Cancel on this same main-actor turn, before the transport task can begin.
        app.retry(original)
        let branch = try #require(app.current)
        #expect(branch.id != chat.id)
        #expect(app.running == branch.id)
        app.stop()
        let interrupted = try #require(app.current?.turns.last)
        #expect(interrupted.state == .stopped)
        app.retry(interrupted)
        #expect(app.current?.turns.count == 1)
        #expect(app.current?.turns.last?.id != interrupted.id)
        app.panel = .memory
        app.lock()
        #expect(app.locked && !app.busy && app.panel == nil)
        await app.flush()
        let restored = try await vault.load()
        #expect(restored.chats.count == 2)
        #expect(restored.chats.first?.turns.last?.state == .stopped)
        #expect(restored.chats.last?.turns.last?.answer == "Keep this")
    }
#endif

@Test func emptyLibraryDefersKeychainAndDoesNotClobberConcurrentCreation() async throws {
    let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: temp) }
    let fresh = Vault(folder: temp)
    #expect(try await fresh.load().chats.isEmpty)
    let url = temp.appending(path: "Library.v1")
    let marker = Data("concurrent library".utf8)
    try marker.write(to: url)
    await #expect(throws: AppFailure.self) { try await fresh.save(Library()) }
    #expect(try Data(contentsOf: url) == marker)
}
