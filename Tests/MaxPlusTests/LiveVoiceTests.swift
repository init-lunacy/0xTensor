import AVFoundation
import Foundation
import Testing
@testable import MaxPlus

@MainActor @Test func voiceProcessingMatchesClientRatesWithoutMixingReferenceChannels() throws {
    for (inputRate, inputs, outputRate, outputs) in [(48000.0, 9, 44100.0, 2), (44100, 1, 48000, 2), (16000, 1, 16000, 1)] {
        // The Mac's nine-channel aggregate has no implicit standard layout.
        let layout = try #require(AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | UInt32(inputs)))
        let input = AVAudioFormat(standardFormatWithSampleRate: inputRate, channelLayout: layout)
        let output = try #require(AVAudioFormat(standardFormatWithSampleRate: outputRate, channels: UInt32(outputs)))
        let io = try DuplexAudio.formats(input: input, output: output)
        #expect(io.microphone.channelCount == 1)
        #expect(io.speakers.channelCount == output.channelCount)
        #expect(io.microphone.sampleRate == inputRate)
        #expect(io.speakers.sampleRate == io.microphone.sampleRate)
        _ = try SpeechPCM(io.microphone)
    }
}

private func frames(_ count: Int, amplitude: Int16 = 0) -> Data {
    let values = [Int16](repeating: amplitude, count: 320*count)
    return values.withUnsafeBytes { Data($0) }
}

@Test func liveDucksBriefNoiseAndConfirmsSustainedSpeech() {
    var detector = TurnDetector()
    #expect(detector.feed(frames(10), replying: true).isEmpty)
    #expect(detector.feed(frames(3, amplitude: 2000), replying: true) == [.duck])
    #expect(detector.feed(frames(6), replying: true) == [.resume])
    #expect(!detector.recording)
    #expect(detector.feed(frames(9, amplitude: 1800), replying: true) == [.duck, .onset])
    #expect(detector.recording)
    #expect(detector.feed(frames(31), replying: false).isEmpty)
    guard case .phrase(let pcm) = detector.feed(frames(1), replying: false).first else {
        Issue.record("Expected endpoint")
        return
    }
    #expect(SpeechPCM.permits(pcm.count))
    #expect(pcm.range(of: frames(9, amplitude: 1800)) != nil)
    #expect(!detector.recording)
    #expect(detector.finish() == nil)
}

@Test func livePauseAndPartialPacketsUseTheSampleClock() {
    var detector = TurnDetector(pauseMS: 1000)
    var sample = frames(18, amplitude: 3000)
    sample.append(frames(49))
    var events: [TurnDetector.Event] = []
    while !sample.isEmpty {
        events += detector.feed(sample.prefix(337), replying: false)
        sample.removeFirst(min(337,sample.count))
    }
    #expect(events == [.onset])
    #expect(detector.recording)
    #expect(detector.feed(frames(1), replying: false).count == 1)
    #expect(!detector.recording)
    #expect(detector.feed(frames(500, amplitude: 40), replying: false).isEmpty)
}

@Test func speechOmitsCodeAndPreservesDecimalNumbers() {
    var parser = SpokenClauses()
    let fence = String(repeating: String(UnicodeScalar(96)), count: 3)
    let text = "**First** use 2.75 cups. \(fence)swift\nhidden()\n\(fence)\nThen mix it."
    #expect(parser.next(text, final: true) == "First use 2.75 cups.")
    #expect(parser.next(text, final: true) == "Then mix it.")
    #expect(parser.next(text, final: true) == nil)
}

@MainActor @Test func localCallTransportRequiresOwnership() {
    let store = Workspace()
    let id = UUID()
    for action in [LiveRequest.Action.interrupt, .audio(32000), .poll(receive: true), .end] {
        let request = LiveRequest(session: id, action: action)
        #expect(!store.live.permitsUpload(request, count: 32000, in: store))
        #expect(throws: LiveFailure.self) { try store.live.handle(request, pcm: nil, in: store, phone: true) }
        guard case .issue = store.respond(to: .live(request)) else { Issue.record("Unauthenticated voice request") ; return }
    }
}

@Test func openingSpeechWaitsForStableTextAndNeverRepeats() {
    var clauses = SpokenClauses()
    #expect(clauses.opening("It costs 4.") == nil)
    #expect(clauses.opening("It costs 4.50 dollars.") == nil)
    #expect(clauses.opening("It costs 4.50 dollars. More") == "It costs 4.50 dollars.")
    let full = "It costs 4.50 dollars. More details follow. And one last thing."
    #expect(clauses.opening(full) == nil)
    #expect(clauses.next(full, final: true) == "More details follow.")
    #expect(clauses.next(full, final: true) == "And one last thing.")
    #expect(clauses.next(full, final: true) == nil)

    var brief = SpokenClauses()
    #expect(brief.opening("Yes! Here is why. ") == "Yes!")
    #expect(brief.next("Yes! Here is why.", final: true) == "Here is why.")
}

@Test func unsafeOpeningsDeferWithoutMovingTheSpeechCursor() {
    let fence = String(repeating: String(UnicodeScalar(96)), count: 3)
    for text in [
        "I spoke to Dr. Smith", "A price of 2.75", "Ask the U.S. team", "Still writing",
        "Here is a line\nwith a break.", "See [a link](url). Next", "<think>Not for speech. ",
        String(repeating: "long ", count: 40), "\(fence)code.\n\(fence)\nSpeak this. "
    ] {
        var candidate = SpokenClauses()
        var control = SpokenClauses()
        #expect(candidate.opening(text) == nil)
        #expect(candidate.next(text, final: true) == control.next(text, final: true))
    }
}

@Test func overlapRequiresPhononMaxPlusAndAvailableResources() {
    var stats = EngineStats(
        memory_governor: .init(limit_bytes: nil, host_headroom_bytes: 128 << 20),
        weights: .init(released: false, restoring: false),
        memory_actual: .init(current_bytes: 0, peak_bytes: 0),
        maximum_context_tokens: 65536, memory_pressure: "normal", thermal_state: "nominal",
        metrics: .init())
    func allowed(_ voice: LiveVoice = .phonon, _ profile: Profile = Profile()) -> Bool {
        SpeechOverlap.allowed(voice: voice, profile: profile, stats: stats)
    }
    #expect(allowed())
    #expect(!allowed(.alba))
    #expect(!allowed(.phonon, Profile(runtime: .stock)))
    stats.thermal_state = "serious"
    #expect(!allowed())
    stats.thermal_state = "nominal"
    stats.memory_pressure = "critical"
    #expect(!allowed())
    stats.memory_pressure = "normal"
    stats.memory_governor?.host_headroom_bytes = (128 << 20) - 1
    #expect(!allowed())
    stats.memory_governor = nil
    #expect(!allowed())
}

@Test func nativeSpeechRequiresExplicitCompatiblePeer() throws {
    let offer = SpeechRoute.capability
    #expect(SpeechRoute.select(remote: true, voice: .phonon, offered: offer) == .handset)
    #expect(SpeechRoute.select(remote: false, voice: .phonon, offered: offer) == .host)
    #expect(SpeechRoute.select(remote: true, voice: .phonon, offered: nil) == .host)
    #expect(SpeechRoute.select(remote: true, voice: .phonon, offered: "future") == .host)
    #expect(SpeechRoute.select(remote: true, voice: .alba, offered: offer) == .host)

    struct Legacy: Codable { let session: UUID; let action: LiveRequest.Action }
    let id = UUID()
    let encoder = JSONEncoder(), decoder = JSONDecoder()
    let previous = try encoder.encode(Legacy(session: id, action: .audio(1024)))
    let request = try decoder.decode(LiveRequest.self, from: previous)
    #expect(request.localSpeech == nil)
    let current = try encoder.encode(LiveRequest(session: id, action: .audio(1024), localSpeech: offer))
    #expect(try decoder.decode(Legacy.self, from: current).session == id)
    let speech = LivePacket(session: id, clause: "Welcome back.")
    let packet = try decoder.decode(LivePacket.self, from: encoder.encode(speech))
    #expect(packet.pcm == nil)
    #expect(packet.clause == "Welcome back.")
}

@Test func speechHandoffOnlyAcceptsOneDeliveredReceipt() throws {
    var state = SpeechHandoff()
    let id = try state.queue()
    let receipt = SpeechReceipt(id: id, outcome: .resume(samples: 2400))
    #expect(throws: LiveFailure.self) { try state.poll(receipt) }
    #expect(throws: LiveFailure.self) { try state.deliver(UUID()) }
    try state.deliver(id)
    #expect(throws: LiveFailure.self) { try state.poll(.init(id: UUID(), outcome: .complete)) }
    #expect(throws: LiveFailure.self) { try state.poll(.init(id: id, outcome: .resume(samples: -1))) }
    #expect(throws: LiveFailure.self) { try state.poll(.init(id: id, outcome: .resume(samples: 576001))) }
    try state.poll(nil)
    try state.poll(receipt)
    #expect(throws: LiveFailure.self) { try state.poll(receipt) }
    #expect(state.take() == .resume(samples: 2400))
    #expect(state.take() == nil)
    let next = try state.queue()
    let clock = ContinuousClock.now
    try state.deliver(next, now: clock)
    #expect(throws: LiveFailure.self) { try state.poll(nil, now: clock.advanced(by: .seconds(36))) }
    state = SpeechHandoff()
    #expect(throws: LiveFailure.self) { try state.poll(receipt) }
    #expect(SpeechRoute.select(remote: true, voice: .phonon, offered: SpeechRoute.legacy) == .handset)
}

@MainActor private final class FakeWorker: LiveSpeech {
    let native: Bool
    var closed = false
    init(_ native: Bool) { self.native = native }
    func close() { closed = true }
    func render(_ text: String, sink: @escaping SpeechSink) async throws {
        if native {
            try await sink(Data(0..<6))
            throw LiveFailure("Worker stopped")
        }
        try await sink(Data(0..<4))
        try await sink(Data(4..<12))
    }
}

@MainActor @Test func doubleHandoffDoesNotReplayQueuedAudio() async throws {
    var starts = [Bool]()
    let voice = try MacSpeechRecovery { mode in starts.append(mode); return FakeWorker(mode) }
    let phone = SpeechCursor(samples: 2)
    var received = Data()
    try await voice.render("Resume") { packet in
        try await phone.forward(packet) { received.append($0) }
    }
    try phone.finish()
    #expect(received == Data(4..<12))
    #expect(starts == [true, false])
    try await voice.render("Continue") { _ in }
    #expect(starts == [true, false])
    voice.close()
    await #expect(throws: CancellationError.self) { try await voice.render("Closed") { _ in } }
}

@MainActor @Test func downstreamRejectionDoesNotRestartSpeech() async throws {
    var starts = 0
    let voice = try MacSpeechRecovery { mode in starts += 1; return FakeWorker(mode) }
    do { try await voice.render("Stop") { _ in throw LiveFailure("Revoked") }; Issue.record("Missing rejection") }
    catch { #expect(starts == 1) }
}

@Test func publicVoiceNoticeContainsOnlyActivityAndMuteState() throws {
    var labels = Set<String>()
    for phase in VoicePresence.Phase.allCases {
        let value = VoicePresence(phase: phase, muted: false)
        let encoded = try JSONEncoder().encode(value)
        let fields = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(Set(fields.keys) == ["phase", "muted"])
        #expect(!value.symbol.isEmpty)
        #expect(labels.insert(value.label).inserted)
    }
    #expect(VoicePresence(phase: .listening, muted: true).symbol == "mic.slash.fill")
    #expect(VoicePresence(phase: .phoneRendering, muted: true).label.contains("iPhone"))
    #expect(VoicePresence(phase: .macRendering, muted: true).label.contains("Mac"))
}

@MainActor @Test func missingNativeMacWorkerUsesVoicePackAndHonorsEndOfAudio() async throws {
    var starts = [Bool]()
    let voice = try MacSpeechRecovery { mode in
        starts.append(mode)
        if mode { throw LiveFailure("Missing helper") }
        return FakeWorker(false)
    }
    let position = SpeechCursor(samples: 6)
    try await voice.render("Already queued") { packet in
        try await position.forward(packet) { _ in Issue.record("Audio replayed") }
    }
    try position.finish()
    #expect(starts == [true, false])
    let invalid = SpeechCursor(samples: 7)
    try await voice.render("Shorter than expected") { packet in
        try await invalid.forward(packet) { _ in Issue.record("Unexpected audio") }
    }
    #expect(throws: LiveFailure.self) { try invalid.finish() }
    voice.close()
}

@Test func voiceHandoffCanRefillBeforeThePlayerDrains() throws {
    let full = SpeechFlow.phoneBuffers
    #expect(full > 3)
    #expect(!SpeechFlow(rendering: true, returning: false, queued: 0).receive)
    let switching = SpeechFlow(rendering: false, returning: true, queued: full)
    let normal = SpeechFlow(rendering: false, returning: false, queued: full)
    #expect(switching.receive)
    #expect(!normal.receive)
    #expect(switching.intervalMS < normal.intervalMS)
    #expect(SpeechFlow(rendering: false, returning: false, queued: 2).receive)
    let id = UUID()
    let data = try JSONEncoder().encode(LivePacket(session: id, macVoice: .compact))
    struct OldClient: Decodable { let session: UUID }
    #expect(try JSONDecoder().decode(OldClient.self, from: data).session == id)
    #expect(try JSONDecoder().decode(LivePacket.self, from: data).macVoice == .compact)
}

@Test func residencyIsIndependentFromStreaming() {
    var stats = EngineStats(memory_governor: .init(limit_bytes: nil, host_headroom_bytes: 512 << 20),
        weights: .init(released: false, restoring: false), memory_actual: .init(current_bytes: 0, peak_bytes: 0),
        maximum_context_tokens: 65536, memory_pressure: "normal", thermal_state: "nominal", metrics: .init())
    func mode(_ event: DispatchSource.MemoryPressureEvent = .normal) -> MacSpeechMode {
        .choose(voice: .phonon, stats: stats, system: event)
    }
    #expect(mode() == .streamed)
    #expect(mode(.warning) == .compact)
    #expect(mode(.critical) != .compact)
    #expect(MacSpeechMode.choose(voice: .heart, stats: stats, system: .normal) == .pack)
    stats.memory_governor?.host_headroom_bytes = (512 << 20) - 1
    #expect(mode() == .compact)
    stats.memory_pressure = "warning"
    stats.memory_governor?.host_headroom_bytes = 0
    #expect(mode() == .compact)
    for severity in ["critical", "urgent", "high"] {
        stats.memory_pressure = severity
        #expect(mode() != .compact)
        #expect(VoicePolicy.limit(for: .nano, system: .normal, pressure: severity, thermal: "nominal") != nil)
    }
    stats.thermal_state = "serious"
    stats.memory_pressure = "normal"
    #expect(mode() != .compact)
    #expect(VoicePolicy.limit(for: .nano, system: .normal, pressure: "normal", thermal: "serious") != nil)
}

@Test func hesitationExtendsOnlyTheCurrentPhrase() {
    var detector = TurnDetector(pauseMS: 640, adaptive: true)
    _ = detector.feed(frames(10, amplitude: 2300) + frames(24) + frames(12, amplitude: 2300), replying: false)
    #expect(detector.endpointMS == 800)
    #expect(detector.feed(frames(39), replying: false).isEmpty)
    #expect(detector.feed(frames(1), replying: false).count == 1)
    #expect(detector.endpointMS == 640)
}

/// These entry checks never reach AVAudioEngine or request system permission.
@MainActor private final class OpeningVoiceTransport: LiveTransport {
    enum Outcome { case unavailable, stale }
    let outcome: Outcome
    var opens = 0
    var ends = 0
    var delayEnd = false
    var discards = 0
    var uploaded = false
    init(_ outcome: Outcome) { self.outcome = outcome }
    func discardUnsentAudio(session: UUID) { discards += 1 }
    func exchange(_ request: LiveRequest, pcm: Data?) async throws -> LivePacket {
        uploaded = uploaded || pcm != nil
        switch request.action {
        case .open:
            opens += 1
            if case .unavailable = outcome {
                throw NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost,
                              userInfo: [NSLocalizedDescriptionKey: "private fixture detail"])
            }
            return LivePacket(session: UUID())
        case .end:
            ends += 1
            while delayEnd { await Task.yield() }
            throw LiveFailure("Cleanup unavailable")
        default:
            Issue.record("Unexpected call action")
            return LivePacket(session: request.session)
        }
    }
}

@MainActor private func openSilentCall(_ call: LiveSession, using transport: OpeningVoiceTransport) {
    call.start(using: transport, open: .open(thread: nil, last: nil, model: "fixture", route: "fixture", voice: .phonon), pauseMS: 640)
}

@MainActor private func awaitVoiceExit(_ call: LiveSession, settled: () -> Bool = { true }) async {
    for _ in 0..<1000 {
        if !call.opening && !call.closing && settled() { return }
        await Task.yield()
    }
    Issue.record("Call entry did not finish")
}

@MainActor @Test func liveEntryDistinguishesDenialFromConnectionFailureWithoutDevices() async {
    let deniedPeer = OpeningVoiceTransport(.unavailable)
    let denied = LiveSession(microphoneAccess: { false })
    openSilentCall(denied, using: deniedPeer)
    await awaitVoiceExit(denied)
    #expect(denied.failure == .init(stage: .microphone, category: .denied))
    #expect(denied.lastTransition == nil)
    #expect(denied.notice?.contains("Settings") == true)
    #expect(deniedPeer.opens == 0)
    #expect(!denied.active && !denied.recording)

    let lostPeer = OpeningVoiceTransport(.unavailable)
    let disconnected = LiveSession(microphoneAccess: { true })
    openSilentCall(disconnected, using: lostPeer)
    await awaitVoiceExit(disconnected)
    #expect(disconnected.failure == .init(stage: .open, side: .unknown, category: .connection, code: NSURLErrorNetworkConnectionLost))
    #expect(disconnected.lastTransition == .microphone)
    #expect(disconnected.notice == "Could not open the voice session. Try reconnecting.")
    #expect(lostPeer.opens == 1 && lostPeer.ends == 0)
    #expect(lostPeer.discards == 1 && !lostPeer.uploaded)
    #expect(!disconnected.active && !disconnected.speaking)
}

@MainActor @Test func staleOpeningPacketNeverStartsCaptureAndFailedCleanupKeepsFirstFailure() async {
    let peer = OpeningVoiceTransport(.stale)
    let call = LiveSession(microphoneAccess: { true })
    openSilentCall(call, using: peer)
    await awaitVoiceExit(call, settled: { peer.ends == 1 })
    #expect(call.failure == .init(stage: .open, side: .unknown, category: .invalidPacket))
    #expect(call.lastTransition == .microphone)
    #expect(!call.active && !call.recording && !call.speaking)
    #expect(call.thread == nil)
    #expect(peer.opens == 1 && peer.ends == 1 && peer.discards == 1)
    #expect(!peer.uploaded)
    #expect(call.notice == "Could not open the voice session. Try reconnecting.")
}

@Test func liveFailureRetainsOnlyAllowlistedConnectionCodes() {
    let unsafe = NSError(domain: "private-path-and-transcript", code: 987654321,
                         userInfo: [NSLocalizedDescriptionKey: "private fixture detail"])
    let failure = LiveCallFailure.capture(unsafe, at: .exchange)
    #expect(failure == .init(stage: .exchange, side: .unknown))
    #expect(!failure.recovery.contains("private"))
    let unknownURL = NSError(domain: NSURLErrorDomain, code: 987654321)
    #expect(LiveCallFailure.capture(unknownURL, at: .open).code == nil)
    let conversion = LiveCallFailure(stage: .formatConversion, category: .conversion)
    #expect(LiveCallFailure.capture(conversion, at: .input) == conversion)
    #expect(!conversion.recovery.contains("Settings"))
    #expect(LiveCallFailure(stage: .input, category: .routeChanged).recovery.contains("interrupted"))
}

@MainActor @Test func liveEntryRetriesPermissionAndReplacesStaleFailureWithoutDevices() async {
    var requests = 0
    let call = LiveSession(microphoneAccess: { requests += 1; return requests == 2 })
    let peer = OpeningVoiceTransport(.unavailable)
    openSilentCall(call, using: peer)
    await awaitVoiceExit(call)
    #expect(requests == 1 && peer.opens == 0 && !peer.uploaded)
    #expect(call.failure?.category == .denied)
    openSilentCall(call, using: peer)
    await awaitVoiceExit(call)
    #expect(requests == 2 && peer.opens == 1)
    #expect(call.failure?.stage == .open && call.failure?.category == .connection)
    #expect(call.lastTransition == .microphone)
    #expect(call.notice?.contains("Settings") == false)
    #expect(!call.active && !call.recording && !call.speaking && !peer.uploaded)
    openSilentCall(call, using: peer)
    await awaitVoiceExit(call)
    #expect(requests == 3 && peer.opens == 1)
    #expect(call.failure?.category == .denied && call.lastTransition == nil)
}

@MainActor @Test func voiceRetryWaitsForTheOriginalSessionToEnd() async {
    let peer = OpeningVoiceTransport(.stale)
    let call = LiveSession(microphoneAccess: { true })
    peer.delayEnd = true
    openSilentCall(call, using: peer)
    for _ in 0..<1000 where !call.closing { await Task.yield() }
    #expect(call.closing && !call.active)
    openSilentCall(call, using: peer)
    #expect(peer.opens == 1)
    peer.delayEnd = false
    await awaitVoiceExit(call)
    openSilentCall(call, using: peer)
    await awaitVoiceExit(call)
    #expect(peer.opens == 2 && peer.ends == 2 && !call.closing)
}
