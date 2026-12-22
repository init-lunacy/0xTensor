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
    #expect(detector.feed(frames(12, amplitude: 1800), replying: true) == [.duck, .onset])
    #expect(detector.recording)
    #expect(detector.feed(frames(7), replying: false).isEmpty)
    guard case .settled = detector.feed(frames(1), replying: false).first else {
        Issue.record("Expected an early snapshot")
        return
    }
    #expect(detector.feed(frames(23), replying: false).isEmpty)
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
    #expect(events.count == 2 && events.first == .onset)
    guard case .settled = events.last else { Issue.record("Expected an early snapshot"); return }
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
    // A voice that is already loaded stays until memory is really short.
    stats.memory_governor?.host_headroom_bytes = 128 << 20
    #expect(mode() == .compact)
    #expect(MacSpeechMode.choose(voice: .phonon, stats: stats, system: .normal, loaded: true) == .streamed)
    #expect(MacSpeechMode.choose(voice: .phonon, stats: stats, system: .warning, loaded: true) == .compact)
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
    #expect(detector.feed(frames(39), replying: false).count == 1) // The early snapshot only.
    #expect(detector.feed(frames(1), replying: false).count == 1)
    #expect(detector.endpointMS == 640)
}

@Test func earlyTranscriptSnapshotIsWithdrawnWhenSpeechResumes() {
    var detector = TurnDetector(pauseMS: 640)
    let opening = frames(10, amplitude: 2300), more = frames(6, amplitude: 2300)
    #expect(detector.feed(opening, replying: false) == [.onset])
    #expect(detector.feed(frames(8), replying: false) == [.settled(opening + frames(8))])
    // A single frame of speech withdraws it, once.
    #expect(detector.feed(more, replying: false) == [.continued])
    let whole = opening + frames(8) + more + frames(8)
    #expect(detector.feed(frames(8), replying: false) == [.settled(whole)])
    // Only silence separates the last snapshot from the phrase that confirms it.
    #expect(detector.feed(frames(24), replying: false) == [.phrase(whole + frames(24))])
    // The next phrase starts clean.
    #expect(detector.feed(opening, replying: false) == [.onset])
}

@Test func interruptionsAreJudgedByWhatWasSaid() {
    let reply = "The sky looks blue because of Rayleigh scattering. Shorter waves scatter more than longer ones."
    func judge(_ words: String, _ reply: String = reply) -> Interruption { Interruption.judge(words, reply: reply) }
    // Its own voice, including a slightly misheard run.
    #expect(judge("Because of Rayleigh scattering.") == .echo)
    #expect(judge("shorter waves scattered more than longer ones") == .echo)
    #expect(judge("2 plus 3 is 5", "Two plus three is five.") == .echo)
    // Listening noises keep the reply going, unless it just asked something.
    for words in ["Yeah", "Mm-hmm.", "Oh, okay", "Got it", ""] { #expect(judge(words) == .acknowledgment) }
    #expect(judge("Yeah", "Do you want the longer version?") == .claim)
    // Real requests always win, even when they borrow the reply's words.
    for words in ["Stop", "No", "Wait, wait", "What is Rayleigh scattering?", "Tell me about sunsets instead"] {
        #expect(judge(words) == .claim)
    }
    #expect(judge("Stop", "I will stop counting at twenty.") == .claim)
    #expect(judge("Hello there", "") == .claim)
}

@Test func answersThatRepeatTheReplyAreStillAnswers() {
    let reply = "Do you want the short or the detailed version?"
    func verdict(_ words: String, spokenMS: Int, playing: Bool, _ reply: String = reply) -> Interruption {
        Interruption.judge(words, reply: reply,
            mayBeEcho: Interruption.mayBeEcho(spokenMS: spokenMS, playing: playing, reply: reply))
    }
    #expect(verdict("The detailed version.", spokenMS: 900, playing: false) == .claim)
    #expect(verdict("Detailed", spokenMS: 400, playing: false) == .claim)
    // Echo ends once playback pauses, so a long repeat is somebody quoting.
    let fact = "Shorter waves scatter more than longer ones."
    #expect(verdict("Shorter waves scatter more", spokenMS: 1300, playing: true, fact) == .claim)
    #expect(verdict("Shorter waves", spokenMS: 380, playing: true, fact) == .echo)
    #expect(verdict("longer ones", spokenMS: 380, playing: false, fact) == .echo)
}

@Test func askingForQuietIsNotAQuestion() {
    for words in ["Stop.", "Okay, stop.", "Hold on a second.", "Wait.", "That's enough, please."] { #expect(Interruption.asksForQuiet(words)) }
    for words in ["No.", "Stop by the store?", "Wait, what was her name?", "Is that it?", "How do I stop it?"] { #expect(!Interruption.asksForQuiet(words)) }
}

@Test func detectorLearnsItsOwnEchoWithoutGoingDeaf() {
    var detector = TurnDetector()
    let echo = frames(14, amplitude: 600) // Leaks through at about 0.018.
    #expect(detector.feed(echo, replying: true).contains(.onset))
    _ = detector.finish()
    detector.learnEcho()
    #expect(!detector.feed(echo, replying: true).contains(.onset))
    _ = detector.feed(frames(10), replying: true)
    #expect(detector.feed(frames(12, amplitude: 2300), replying: true).contains(.onset))
    // Repeated loud echo cannot raise the bar past ordinary speech.
    for _ in 0..<5 {
        _ = detector.feed(frames(14, amplitude: 9000), replying: true)
        _ = detector.finish()
        detector.learnEcho()
    }
    #expect(detector.feed(frames(12, amplitude: 2300), replying: true).contains(.onset))
}

@Test func ledgerReportsOnlyWordsThatReachedTheSpeaker() {
    var ledger = SpokenLedger()
    #expect(ledger.heard(5000).text.isEmpty)
    ledger.add("One two three four.")
    ledger.rendered(24000)
    ledger.rendered(24000)
    ledger.finishLine()
    ledger.add("Five six seven eight nine ten.")
    #expect(ledger.heard(0).text.isEmpty)
    #expect(ledger.heard(1000).text == "One two")
    #expect(ledger.heard(1000).all == false)
    #expect(ledger.heard(2000).text == "One two three four.")
    #expect(ledger.heard(3000).text.hasPrefix("One two three four. Five six"))
    #expect(ledger.heard(60000).all)
}

@Test func modelIsToldWhatWasHeardAfterAnInterruption() async throws {
    var cutOff = Turn(question: "Why is the sky blue?", mode: .local, effort: .none)
    cutOff.answer = "Because of scattering. Also sunsets."
    cutOff.state = .stopped
    let next = Turn(question: "And at night?", mode: .local, effort: .none)
    func messages(_ turn: Turn) async throws -> [[String: Any]] {
        let data = try await RequestPlan(turns: [turn], current: next).encoded(using: Vault())
        return try #require((JSONSerialization.jsonObject(with: data) as? [String: Any])?["messages"] as? [[String: Any]])
    }
    // An ordinary stopped reply still stays out of the conversation.
    #expect(try await messages(cutOff).count == 1)
    cutOff.heard = "Because of scattering."
    let sent = try await messages(cutOff)
    #expect(sent.count == 3)
    #expect(sent[1]["content"] as? String == "Because of scattering.…")
    let note = SpokenLedger.note(after: cutOff)
    #expect(note.contains("after \"Because of scattering.\"") && note.contains("unheard: \"Also sunsets.\""))
    cutOff.heard = ""
    #expect(SpokenLedger.note(after: cutOff).contains("both messages"))
    cutOff.heard = nil
    #expect(SpokenLedger.note(after: cutOff).isEmpty)
    // Older saved chats have no such field.
    let saved = try JSONEncoder().encode(cutOff)
    #expect(!String(decoding: saved, as: UTF8.self).contains("heard"))
    #expect(try JSONDecoder().decode(Turn.self, from: saved).heard == nil)
}

@Test func loadedPhoneDecoderIsNotEvictedByItsOwnMemoryUse() {
    func listens(_ headroom: Int, loaded: Bool, constrained: Bool = false, phone: Double? = nil) -> Bool {
        VoicePlacement.choose(goal: .automatic, headroomMiB: headroom, constrained: constrained, macPressure: false,
                              nano: true, phonon: true, nanoLoaded: loaded, phoneRTF: phone, macRTF: 0.1).input
    }
    #expect(listens(2600, loaded: false))
    #expect(!listens(1200, loaded: false))
    #expect(listens(1200, loaded: true))
    // Heat, battery and a slower phone still win.
    #expect(!listens(1200, loaded: true, constrained: true))
    #expect(!listens(1200, loaded: true, phone: 0.5))
}

@Test func overlapFlagsStayOptionalForOlderPeers() throws {
    let session = UUID()
    let plain = try JSONEncoder().encode(LiveRequest(session: session, action: .interrupt))
    let text = String(decoding: plain, as: UTF8.self)
    #expect(!text.contains("heardMS") && !text.contains("overlapped"))
    var cut = LiveRequest(session: session, action: .interrupt)
    cut.heardMS = 1200
    #expect(try JSONDecoder().decode(LiveRequest.self, from: JSONEncoder().encode(cut)).heardMS == 1200)
}

/// Frames of quiet until the phrase ends, given how finished it sounded at each look.
private func quietBeforeTurn(_ looks: Double..., pause: Int = 640) -> Int {
    var detector = TurnDetector(pauseMS: pause), looks = looks
    _ = detector.feed(frames(10, amplitude: 2300), replying: false)
    for frame in 1...100 {
        for event in detector.feed(frames(1), replying: false) {
            if case .settled = event, !looks.isEmpty { detector.expect(looks.removeFirst()) }
            if case .phrase = event { return frame * 20 }
        }
    }
    return 0
}

@Test func soundingFinishedShortensThePauseAndTrailingOffExtendsIt() {
    #expect(quietBeforeTurn() == 640) // Without the model nothing changes.
    #expect(quietBeforeTurn(0.95) == 240)
    #expect(quietBeforeTurn(0.7) == 640)
    #expect(quietBeforeTurn(0.1, 0.1) == 1280)
    #expect(quietBeforeTurn(0.1, 0.95) == 340)
    #expect(quietBeforeTurn(0.1, 0.7) == 640)
    #expect(quietBeforeTurn(0.95, pause: 1050) > quietBeforeTurn(0.95)) // Patient stays more patient.
}

@Test func laterSentencesAreVoicedTogetherWithoutLosingWords() {
    var clauses = SpokenClauses()
    let answer = "Sure thing. Start with Kyoto. It has temples everywhere. " + String(repeating: "Then take the train to Tokyo. ", count: 12)
    var lines = [clauses.opening(answer) ?? ""]
    while let line = clauses.passage(answer) { lines.append(line); if lines.count > 40 { break } }
    #expect(lines[0] == "Sure thing.")
    #expect(lines[1].hasPrefix("Start with Kyoto. It has temples"))
    #expect(lines.dropFirst().allSatisfy { $0.count <= 240 })
    #expect(lines.joined(separator: " ") == answer.trimmingCharacters(in: .whitespaces))
}

@Test func callInstructionsStayInPlaceSoEarlierPromptsCanBeReused() async throws {
    let vault = Vault(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    var first = Turn(question: "One?", mode: .local, effort: .none)
    first.answer = "Yes."
    first.state = .complete
    let second = Turn(question: "Two?", mode: .local, effort: .none)
    func questions(_ turns: [Turn], _ current: Turn) async throws -> [String] {
        var plan = RequestPlan(turns: turns, current: current)
        plan.guide = "GUIDE"
        plan.guided = first.id
        let body = try JSONSerialization.jsonObject(with: try await plan.encoded(using: vault)) as? [String: Any]
        return (body?["messages"] as? [[String: Any]] ?? []).filter { $0["role"] as? String == "user" }
            .compactMap { $0["content"] as? String }
    }
    let opening = try await questions([], first)
    #expect(opening == ["GUIDE\n\nOne?"])
    #expect(try await questions([first], second) == opening + ["Two?"])
    // An opening turn that is no longer sent cannot take the instructions with it.
    first.state = .failed
    #expect(try await questions([first], second) == ["GUIDE\n\nTwo?"])
}

@Test func spokenRepliesStartEarlyUnlessTurnedOff() throws {
    let name = "early-speech-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(SpeechOverlap.enabled(defaults))
    defaults.set(false, forKey: SpeechOverlap.preference)
    #expect(!SpeechOverlap.enabled(defaults))
}

@MainActor @Test func pairedTransportNeverUploadsUnfinishedSpeech() async {
    let peer = OpeningVoiceTransport(.unavailable)
    #expect(await peer.anticipate(frames(40, amplitude: 2000), session: UUID()) == nil)
    #expect(!peer.uploaded && peer.opens == 0)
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
