#if DEBUG
import AVFoundation
import CryptoKit
import Network
import Testing
@testable import MaxPlus

@Test func captureProducesBoundedMonoPCM() throws {
    for n in [-1, 7999, 8001, SpeechPCM.maxBytes + 2, Int.max] {
        #expect(!SpeechPCM.permits(n))
    }
    #expect(SpeechPCM.permits(8000))
    #expect(SpeechPCM.permits(3_840_000))
    let fmt = try #require(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2))
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 4800))
    buffer.frameLength = 4800
    for c in 0..<2 {
        buffer.floatChannelData![c].update(repeating: 0.5, count: 4800)
    }
    let pcm = try SpeechPCM(fmt)
    for _ in 0..<10 { pcm.append(buffer) }
    let data = try pcm.finish()
    #expect(data.count == 32000)
    #expect(data.contains { $0 != 0 })
    #expect(throws: SpeechPCM.Failure.self) { try pcm.finish() }
}

@MainActor @Test func nanoWarmupIsSingleAndInterruptible() async throws {
    let domain = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: domain))
    defer { defaults.removePersistentDomain(forName: domain) }
    let service = TranscriptionService(defaults)
    service.kind = .local
    service.prepareNano { Issue.record("Local API must not start Nano") }
    service.kind = .nano
    let events = AsyncStream<String>.makeStream()
    let timeout = Task {
        try await Task.sleep(for: .seconds(4))
        events.continuation.finish()
    }
    defer { timeout.cancel(); events.continuation.finish() }
    var steps = events.stream.makeAsyncIterator()
    service.prepareNano {
        events.continuation.yield("preparing")
        defer { events.continuation.yield("released") }
        try await Task.sleep(for: .seconds(3))
        Issue.record("Interruption did not release the preparation helper")
    }
    service.prepareNano { Issue.record("Duplicate warm-up") }
    try #require(await steps.next() == "preparing")
    #expect(!service.running)
    let turn = Task {
        try await service.transcribe(Data(repeating: 0, count: 8000), using: service.plan)
    }
    for _ in 0..<100 where !service.running { await Task.yield() }
    #expect(service.running)
    turn.cancel()
    await #expect(throws: CancellationError.self) { try await turn.value }
    #expect(await steps.next() == "released")
    #expect(!service.running)
}

@MainActor @Test func localAPIUsesOnlyWAVAndSelectedMetadata() throws {
    let domain = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: domain))
    defer { defaults.removePersistentDomain(forName: domain) }
    let service = TranscriptionService(defaults)
    service.kind = .local
    let plan = service.plan
    let api = try #require(plan.backend as? LocalTranscriptionAPI)
    let request = try api.request(Data(repeating: 0, count: 8000))
    #expect(request.httpMethod == "POST")
    let body = try #require(request.httpBody)
    let start = try #require(body.range(of: Data("RIFF".utf8))).lowerBound
    #expect(body[start+8..<start+16] == Data("WAVEfmt ".utf8))
    #expect(body[start+24..<start+28] == Data([128,62,0,0]))
    #expect(body[start+44..<start+8044].allSatisfy { $0 == 0 })
    #expect(String(decoding: body.prefix(start), as: UTF8.self).contains("whisper-1"))
    service.model = "other"
    #expect(service.plan.identifier != plan.identifier)
    for invalid in ["http://localhost:8080/x", "http://127.0.0.1:80@outside.test:80/x",
                    "http://192.168.1.3:80/x", "http://127.0.0.1/x", "https://example.com:8080/x"] {
        service.endpoint = invalid
        #expect(service.plan.backend == nil)
    }
}

/// A failed or interrupted warm-up is tried again. A recent good one is not repeated.
@MainActor @Test func missedPreparationIsRetried() async throws {
    let domain = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: domain))
    defer { defaults.removePersistentDomain(forName: domain) }
    let service = TranscriptionService(defaults)
    service.kind = .nano
    let ran = AsyncStream<Int>.makeStream()
    var runs = ran.stream.makeAsyncIterator()
    service.prepareNano { ran.continuation.yield(1); throw CancellationError() }
    #expect(await runs.next() == 1)
    for _ in 0..<50 { await Task.yield() }
    #expect(!service.prepared)
    service.prepareNano { ran.continuation.yield(2) }
    #expect(await runs.next() == 2)
    while !service.prepared { await Task.yield() }
    service.prepareNano { Issue.record("Recently prepared") }
    for _ in 0..<50 { await Task.yield() }
}

/// Speaking again withdraws the last phrase, but its decoder cannot stop at once.
@MainActor @Test func nextPhraseWaitsForWithdrawnOne() async throws {
    let domain = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: domain))
    defer { defaults.removePersistentDomain(forName: domain) }
    let service = TranscriptionService(defaults)
    service.kind = .nano
    let gate = AsyncStream<Void>.makeStream()
    service.prepareNano { // Ignores cancellation, like a native model load.
        await Task.detached { for await _ in gate.stream {} }.value
    }
    let phrase = Data(repeating: 0, count: 8000)
    let first = Task { try await service.transcribe(phrase, using: service.plan) }
    while !service.running { await Task.yield() }
    await #expect(throws: VoiceFailure.self) { // Nobody withdrew the first one yet.
        try await service.transcribe(phrase, using: service.plan)
    }
    first.cancel()
    let second = Task { try await service.transcribe(phrase, using: service.plan) }
    for _ in 0..<20 { await Task.yield() }
    gate.continuation.finish()
    await #expect(throws: CancellationError.self) { try await first.value }
    // It reached the recognizer, which the test bundle does not include.
    await #expect { try await second.value } throws: {
        ($0 as? VoiceFailure)?.message == "This build is missing the Nano model."
    }
    #expect(!service.running)
}

@MainActor @Test func revocationInvalidatesApprovedUploadEvenAfterReenable() async throws {
    let domain = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: domain))
    defer { defaults.removePersistentDomain(forName: domain) }
    let legacy = try JSONEncoder().encode(PhonePermissions.Access())
    #expect(!String(decoding: legacy, as: UTF8.self).contains("remoteSpeech"))
    defaults.set(legacy, forKey: "phone.permissions.v1")
    let host = PhoneHost(defaults: defaults)
    let voice = VoiceCenter(defaults: defaults)
    voice.transcription.kind = .local
    voice.transcription.endpoint = "http://127.0.0.1:1/test"
    let scratch = URL.temporaryDirectory.appending(path: domain)
    let store = Workspace(vault: Vault(folder: scratch, key: SymmetricKey(size: .bits256)),
                          selections: SelectionStore(url: scratch.appending(path: "Selection.json")), phone: host, voice: voice)
    store.ready = true
    store.locked = false
    store.engine.previewReady()
    let route = try #require(store.phoneSpeech?.id)
    let grant = PhoneGrant()
    host.fixture(store, grant: grant, session: { true })
    defer { host.pause() }
    for _ in 0..<100 where !host.available { try await Task.sleep(for: .milliseconds(25)) }
    let port = try #require(host.fixturePort)
    let client = PhoneLink(NWConnection(host: "127.0.0.1", port: port, using: grant.parameters()))
    let id = UUID()
    var blocked = false
    client.start {
        client.send(PhoneRequest.transcribe(id: id, route: route, bytes: 8000)) {
            client.read(PhoneResponse.self, limit: 4096) { response in
                guard case .audioReady(id) = response else { Issue.record("Missing approval"); return }
                host.settings.access.macSpeech = false
                #expect(store.phoneSpeech == nil)
                #expect(!PhonePermissions(defaults: defaults).access.macSpeech)
                host.settings.access.macSpeech = true
                client.sendAudio(Data(repeating: 0, count: 8000)) {
                    client.read(PhoneResponse.self, limit: 4096) { result in
                        if case .issue(let message) = result { blocked = message.contains("unavailable") }
                    }
                }
            }
        }
    }
    for _ in 0..<120 where !blocked { try await Task.sleep(for: .milliseconds(25)) }
    #expect(blocked)
    host.settings.access.dictation = false
    #expect(store.phoneSpeech == nil)
    defaults.set(Data(), forKey: "phone.permissions.v1")
    #expect(!PhonePermissions(defaults: defaults).access.permitsSpeech)
}
#endif
