import AVFoundation
import Observation

/// Fixed categories only: never retain an NSError, its userInfo, or call content.
struct LiveCallFailure: Error, Equatable, Sendable {
    enum Stage: String, Sendable {
        case microphone, open, audioSession, voiceProcessing, formatConversion, engineStart
        case input, exchange, synthesis, playbackQueued, playbackCompleted
    }
    enum Side: String, Sendable { case local, unknown }
    enum Category: String, Sendable { case denied, routeChanged, conversion, invalidPacket, unavailable, connection, unknown }
    let stage: Stage
    let side: Side
    let category: Category
    let code: Int?

    init(stage: Stage, side: Side = .local, category: Category = .unknown, code: Int? = nil) {
        self.stage = stage
        self.side = side
        self.category = category
        self.code = code
    }

    static func capture(_ error: Error, at stage: Stage) -> Self {
        if let failure = error as? Self { return failure }
        let value = error as NSError
        // Only documented connection codes; never copy descriptions or userInfo.
        let codes = [NSURLErrorTimedOut, NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost,
                     NSURLErrorNetworkConnectionLost, NSURLErrorNotConnectedToInternet]
        let code = value.domain == NSURLErrorDomain && codes.contains(value.code) ? value.code : nil
        return .init(stage: stage, side: stage == .open || stage == .exchange ? .unknown : .local,
                     category: code == nil ? .unknown : .connection, code: code)
    }

    var recovery: String {
        switch stage {
        case .microphone:
            #if os(iOS)
            return "Allow microphone access for 0xTensor in Settings, then try again."
            #else
            return "In System Settings → Privacy & Security → Microphone, allow 0xTensor."
            #endif
        case .open: return "Could not open the voice session. Try reconnecting."
        case .audioSession: return "Could not activate device audio. Check your audio route and start again."
        case .voiceProcessing: return "Voice processing could not start. Check your audio device and start again."
        case .formatConversion: return "Audio conversion stopped. Check your audio device and start again."
        case .engineStart: return "The audio engine could not start. Check your audio device and start again."
        case .input: return category == .routeChanged ? "Your audio route changed or was interrupted. Start again." : "Audio input stopped. Start again."
        case .exchange: return "The voice exchange stopped. Try reconnecting."
        case .synthesis: return "Voice synthesis stopped. Start again."
        case .playbackQueued, .playbackCompleted: return "Your speaker is unavailable. Check your audio device and start again."
        }
    }
}

/// Serial transport, immediate local interruption. A reply from before a cut
/// may update the chat destination but can never enqueue more sound.
@MainActor @Observable final class LiveSession {
    private(set) var active = false
    private(set) var opening = false
    private(set) var muted = false
    private(set) var status = "Ready"
    private(set) var level = 0.0
    private(set) var heard = ""
    private(set) var answer = ""
    private(set) var thread: UUID?
    private(set) var speaking = false
    private(set) var notice: String?
    private(set) var recording = false
    private(set) var failure: LiveCallFailure?
    private(set) var lastTransition: LiveCallFailure.Stage?
    @ObservationIgnored private let microphoneAccess: @MainActor () async -> Bool
    @ObservationIgnored private let makeAudio: @MainActor () -> any CallAudio

    init(microphoneAccess: @escaping @MainActor () async -> Bool = {
        await AVCaptureDevice.requestAccess(for: .audio)
    }, audio: @escaping @MainActor () -> any CallAudio = { DuplexAudio() }) {
        self.microphoneAccess = microphoneAccess
        makeAudio = audio
    }
    @ObservationIgnored private var detector = TurnDetector()
    @ObservationIgnored private var audio: (any CallAudio)?
    @ObservationIgnored private var pending: Data?
    @ObservationIgnored private var cut = false
    @ObservationIgnored private var epoch = UUID()
    @ObservationIgnored private var stage = LivePacket.Stage.listening
    private var session: UUID?
    var closing: Bool { session != nil && !active && !opening }
    @ObservationIgnored private weak var transport: (any LiveTransport)?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var lastMeter = ContinuousClock.now

    @ObservationIgnored private var decoding: Task<Void, Never>?
    @ObservationIgnored private var transcript: String?
    // Keep the last guess after it is withdrawn. Decoders accept one job at a time,
    // so the next request waits for a cancelled one to leave.
    @ObservationIgnored private var guess: Task<String?, Never>?
    @ObservationIgnored private var guessHolds = false
    @ObservationIgnored private var pause = 0
    // The reply is paused while a possible interruption is judged.
    @ObservationIgnored private var yielding = false
    @ObservationIgnored private var overlapped = false
    @ObservationIgnored private var lastAudible: ContinuousClock.Instant?
    @ObservationIgnored private var heardMS: Int?
    @ObservationIgnored private var unverified = false

    #if os(iOS)
    @ObservationIgnored private var useNano = false
    @ObservationIgnored private var nanoLoaded = false
    @ObservationIgnored private var useSpeaker = false
    @ObservationIgnored private var inputTiming = VoicePlacement.Timing()
    @ObservationIgnored private var placement = VoicePlacement(input: false, output: false)

    private func plan(_ packet: LivePacket) {
        let goal = VoicePlacement.Goal(rawValue: packet.placementGoal ?? "") ?? .automatic
        placement = .current(goal: goal, macPressure: packet.macPressure ?? false,
                             nano: useNano, phonon: useSpeaker, nanoLoaded: nanoLoaded,
                             phoneRTF: inputTiming.median, macRTF: packet.macRTF)
    }
    @ObservationIgnored private let handset = HandsetSpeech()
    @ObservationIgnored private var macRendering = false
    @ObservationIgnored private let island = VoiceNotice()
    private(set) var presence = VoicePresence(phase: .listening, muted: false)
    private var rendering: Bool { handset.busy }
    private var returning: Bool { handset.handingBack }
    private var receiptReady: Bool { handset.hasReceipt }
    #else
    private var rendering: Bool { false }
    private var returning: Bool { false }
    private var receiptReady: Bool { false }
    #endif

    var canInterrupt: Bool {
        decoding != nil || speaking || rendering || stage != .listening || pending != nil
    }

    func start(using transport: any LiveTransport, open: LiveRequest.Action, pauseMS: Int, allowPhone: Bool = true, adaptive: Bool = true, phoneInput: Bool = false) {
        guard loop == nil else { return }
        let id = UUID()
        session = id
        self.transport = transport
        opening = true
        heard = ""
        answer = ""
        status = "Connecting"
        notice = nil
        failure = nil
        lastTransition = nil
        detector = TurnDetector(pauseMS: pauseMS, adaptive: adaptive)
        loop = Task {
            var opened = false
            var operation = LiveCallFailure.Stage.microphone
            do {
                let allowed = await microphoneAccess()
                try Task.checkCancellation()
                guard allowed else {
                    throw LiveCallFailure(stage: .microphone, category: .denied)
                }
                lastTransition = .microphone
                operation = .open
                let initial = try await transport.exchange(.init(session: id, action: open), pcm: nil)
                opened = true
                guard initial.session == id else { throw LiveCallFailure(stage: .open, side: .unknown, category: .invalidPacket) }
                lastTransition = .open
                thread = initial.thread
                try Task.checkCancellation()
                let io = makeAudio()
                audio = io
                io.transition = { [weak self] phase in
                    guard let self, session == id, opening || active else { return }
                    lastTransition = phase
                }
                try io.start { [weak self] result in
                    guard let self, session == id, active else { return }
                    switch result {
                    case .success(let data):
                        if !data.isEmpty { lastTransition = .input }
                        if !muted { capture(data) }
                    case .failure(let issue):
                        failure = issue
                        notice = issue.recovery
                        stop()
                    }
                }
                active = true
                opening = false
                Task { await SmartTurn.shared.prepare() }
                status = "Listening"
                #if os(iOS)
                useNano = phoneInput && initial.acceptsTranscript == true && PhoneNano.installed
                useSpeaker = allowPhone
                plan(initial)
                if placement.input { warmNano() }
                handset.prepare(open, allowed: placement.output)
                presence = VoicePresence(phase: .listening, muted: false)
                island.begin(presence)
                refresh()
                #endif
                var lastExchange = ContinuousClock.now
                while !Task.isCancelled {
                    let flow = SpeechFlow(rendering: rendering, returning: returning, queued: io.queued)
                    let interval = stage == .listening && !rendering ? 960 : flow.intervalMS
                    let action: LiveRequest.Action
                    var pcm: Data?
                    if cut {
                        cut = false
                        action = .interrupt
                    } else if let buffer = pending {
                        pending = nil
                        stage = .transcribing
                        if let words = transcript {
                            transcript = nil
                            action = .transcript(words)
                        } else {
                            pcm = buffer
                            action = .audio(buffer.count)
                        }
                    } else if receiptReady || lastExchange.duration(to: .now) >= .milliseconds(interval) {
                        action = .poll(receive: flow.receive)
                    } else {
                        refresh()
                        let delay = rendering ? 12 : min(40, interval)
                        try await Task.sleep(until: min(lastExchange.advanced(by: .milliseconds(interval)),
                                                        ContinuousClock.now.advanced(by: .milliseconds(delay))),
                                             clock: .continuous)
                        continue
                    }
                    let owner = epoch
                    var request = LiveRequest(session: id, action: action)
                    switch action {
                    case .interrupt: request.heardMS = heardMS; heardMS = nil
                    case .audio:
                        request.overlapped = unverified ? true : nil
                        io.beginReply()
                    case .transcript: io.beginReply()
                    default: break
                    }
                    #if os(iOS)
                    switch action {
                    case .audio, .transcript: request.localSpeech = placement.output ? handset.offer() : nil
                    default: break
                    }
                    if case .poll = action { request.receipt = handset.takeReceipt() }
                    refresh()
                    #endif
                    operation = .exchange
                    let packet = try await transport.exchange(request, pcm: pcm)
                    lastExchange = .now
                    guard packet.session == id else { throw LiveCallFailure(stage: .exchange, side: .unknown, category: .invalidPacket) }
                    lastTransition = .exchange
                    thread = packet.thread
                    try Task.checkCancellation()
                    guard owner == epoch else { continue }
                    heard = packet.heard
                    answer = packet.answer
                    if let problem = packet.notice {
                        io.cut()
                        notice = problem
                        dropDecoding()
                        #if os(iOS)
                        handset.interrupt()
                        #endif
                    }
                    stage = packet.stage
                    #if os(iOS)
                    if stage == .listening {
                        plan(packet)
                        handset.prepare(open, allowed: placement.output)
                    }
                    macRendering = packet.renderingOnMac == true
                    if stage == .listening && handset.handingBack { handset.receivedMacAudio() }
                    #endif
                    if let clause = packet.clause {
                        #if os(iOS)
                        guard packet.pcm == nil, let clauseID = packet.clauseID else {
                            throw LiveFailure("Ambiguous voice packet.")
                        }
                        operation = .synthesis
                        try handset.play(clause, id: clauseID, on: io) { [weak self] failure in
                            guard let self, session == id, active else { return }
                            if let problem = failure {
                                self.failure = .init(stage: .playbackQueued, category: .unavailable)
                                notice = problem.errorDescription
                                stop()
                            }
                            else { refresh() }
                        }
                        #else
                        throw LiveFailure("Unexpected speech packet.")
                        #endif
                    } else if let bytes = packet.pcm {
                        #if os(iOS)
                        handset.receivedMacAudio()
                        #endif
                        operation = .playbackQueued
                        try io.play(bytes)
                    }
                    refresh()
                }
            } catch {
                if !Task.isCancelled {
                    let issue = LiveCallFailure.capture(error, at: operation)
                    failure = issue
                    notice = (error as? LiveFailure)?.errorDescription ?? issue.recovery
                }
            }
            stopAudio()
            if opened {
                let end = LiveRequest(session: id, action: .end)
                _ = try? await transport.exchange(end, pcm: nil)
            }
            session = nil
            loop = nil
        }
    }

    private func refresh() {
        speaking = (audio?.queued ?? 0) > 0
        if recording { status = "Hearing you" }
        else if speaking { status = "Speaking" }
        else if decoding != nil || pending != nil || stage == .transcribing { status = "Transcribing" }
        else if rendering || stage == .thinking || stage == .speaking { status = "Thinking" }
        else { status = muted ? "Muted" : "Listening" }
        #if os(iOS)
        guard active else { return }
        let phase: VoicePresence.Phase
        if decoding != nil { phase = .phoneTranscription }
        else if recording { phase = .hearing }
        else if handset.handingBack { phase = .handingBack }
        else if rendering { phase = .phoneRendering }
        else if speaking { phase = handset.localAudio ? .phonePlayback : .macPlayback }
        else if macRendering { phase = .macRendering }
        else if pending != nil || stage == .transcribing { phase = .transcribing }
        else if stage == .thinking || stage == .speaking { phase = .thinking }
        else if handset.preparing { phase = .preparing }
        else { phase = .listening }
        let next = VoicePresence(phase: phase, muted: muted)
        if presence != next { presence = next }
        island.publish(next)
        #endif
    }

    private func capture(_ data: Data) {
        if speaking, !yielding { lastAudible = .now }
        for event in detector.feed(data, replying: canInterrupt) {
            switch event {
            case .duck: audio?.duck(true)
            case .resume: audio?.duck(false)
            case .onset:
                notice = nil
                overlapped = canInterrupt || lastAudible.map { $0.duration(to: .now) < .milliseconds(800) } == true
                if canInterrupt { yielding = true; audio?.hold(true) }
                audio?.duck(false)
                recording = true
                refresh()
            case .settled(let bytes):
                pause += 1
                weigh(bytes)
            case .continued:
                pause += 1
                withdrawGuess()
            case .phrase(let bytes):
                pause += 1
                acceptPhrase(bytes)
                recording = false
                refresh()
            }
        }
        if yielding, recording, detector.spokenMS >= Interruption.sustainedMS { interrupt(keepingPhrase: true) }
        if lastMeter.duration(to: .now) > .milliseconds(42) {
            level = detector.level
            lastMeter = .now
        }
    }

    /// Somebody went quiet. Judge whether they finished, and transcribe early only if it seems likely.
    private func weigh(_ pcm: Data) {
        let moment = pause
        Task {
            let finished = await SmartTurn.shared.finished(pcm)
            guard moment == pause, active, recording else { return }
            if let finished { detector.expect(finished) }
            guard !guessHolds, pcm.count <= TurnDetector.settleLimit,
                  yielding || finished ?? 1 >= TurnDetector.unsure else { return }
            anticipate(pcm)
            if yielding { reviewEarly() }
        }
    }

    /// Spend the endpoint pause transcribing. Nothing reaches the chat until it ends.
    private func anticipate(_ pcm: Data) {
        let previous = guess, owner = epoch
        if guessHolds { previous?.cancel() } // A finished phrase may still be using it.
        guessHolds = true
        guess = Task {
            _ = await previous?.value
            guard !Task.isCancelled, owner == epoch, active else { return nil }
            return await decode(pcm, owner: owner)
        }
    }

    private func withdrawGuess() {
        if guessHolds { guess?.cancel() }
        guessHolds = false
    }

    /// Let a reply resume as soon as the words show nobody asked it to stop.
    private func reviewEarly() {
        guard let candidate = guess else { return }
        Task {
            guard let words = await candidate.value, active, yielding, recording,
                  guessHolds, guess == candidate else { return }
            let possible = Interruption.mayBeEcho(spokenMS: detector.spokenMS, playing: true, reply: answer)
            switch Interruption.judge(words, reply: answer, mayBeEcho: possible) {
            case .claim: interrupt(keepingPhrase: true)
            case let other:
                _ = detector.finish()
                recording = false
                carryOn(after: other)
            }
        }
    }

    private func carryOn(after verdict: Interruption) {
        if verdict == .echo { detector.learnEcho() }
        guard !recording else { return } // A newer phrase is still being judged.
        withdrawGuess()
        yielding = false
        audio?.hold(false)
        refresh()
    }

    private func dropDecoding() {
        guess?.cancel()
        guessHolds = false
        decoding?.cancel()
        decoding = nil
        transcript = nil
    }

    private func decode(_ pcm: Data, owner: UUID) async -> String? {
        #if os(iOS)
        guard placement.input, PhoneNano.available else { return nil }
        let allowed: @MainActor @Sendable () -> Bool = { [weak self] in
            self?.epoch == owner && self?.active == true && self?.placement.input == true
        }
        // A cold load takes far longer than the Mac needs for the whole phrase.
        guard await PhoneNano.shared.ready else { nanoLoaded = false; warmNano(); return nil }
        let start = ProcessInfo.processInfo.systemUptime
        let words = try? await PhoneNano.shared.transcript(pcm, authorized: allowed)
        if words != nil {
            inputTiming.record(seconds: ProcessInfo.processInfo.systemUptime - start, bytes: pcm.count)
        }
        return words
        #else
        guard let session, let transport else { return nil }
        return await transport.anticipate(pcm, session: session)
        #endif
    }

    #if os(iOS)
    /// Loads in the background and keeps the decoder for as long as this call listens here.
    private func warmNano() {
        let id = session
        Task { [weak self] in
            await PhoneNano.shared.warm(authorized: { [weak self] in
                self?.session == id && self?.active == true && self?.placement.input == true
            })
            let loaded = await PhoneNano.shared.ready
            if self?.session == id { self?.nanoLoaded = loaded }
        }
    }
    #endif

    private func acceptPhrase(_ pcm: Data) {
        let early = guessHolds ? guess : nil, previous = guess, owner = epoch
        let contested = yielding, overlapped = overlapped, spoken = detector.spokenMS
        guessHolds = false
        decoding = Task {
            var words = await early?.value
            if early == nil {
                _ = await previous?.value
                #if os(iOS)
                words = await decode(pcm, owner: owner)
                #endif
            }
            guard !Task.isCancelled, owner == epoch, active else { return }
            decoding = nil
            let possible = (contested || overlapped)
                && Interruption.mayBeEcho(spokenMS: spoken, playing: contested, reply: answer)
            if contested || overlapped {
                let verdict = words.map { Interruption.judge($0, reply: answer, mayBeEcho: possible) }
                    ?? (!contested || spoken >= Interruption.unclearMS ? .claim : .acknowledgment)
                // After the reply has finished, even a short "yeah" is a turn.
                // A short burst nobody could transcribe is usually the speaker. Raise the bar for the next one.
                if words == nil, verdict == .acknowledgment { detector.learnEcho() }
                if verdict == .echo || contested && verdict != .claim { carryOn(after: verdict); return }
                if contested, yielding { interrupt(keepingPhrase: recording) }
            }
            transcript = words.flatMap { $0.isEmpty ? nil : $0 }
            pending = pcm
            unverified = words == nil && possible
            refresh()
        }
    }

    func interrupt() { interrupt(keepingPhrase: false) }

    private func interrupt(keepingPhrase: Bool) {
        if keepingPhrase { decoding?.cancel(); decoding = nil; transcript = nil } else { dropDecoding() }
        yielding = false
        heardMS = audio?.playedMS
        #if os(iOS)
        handset.interrupt()
        macRendering = false
        #endif
        epoch = UUID()
        if let session { transport?.discardUnsentAudio(session: session) }
        audio?.cut()
        pending = nil
        stage = .listening
        cut = true
        refresh()
    }

    func finishPhrase() {
        if let pcm = detector.finish() { acceptPhrase(pcm) }
        recording = false
        refresh()
    }

    func toggleMute() {
        muted.toggle()
        _ = detector.finish()
        withdrawGuess()
        recording = false
        yielding = false
        audio?.hold(false)
        audio?.duck(false)
        level = 0
        refresh()
    }

    func stop() {
        if let session { transport?.discardUnsentAudio(session: session) }
        loop?.cancel()
        stopAudio()
    }

    private func stopAudio() {
        // Invalidate every in-flight turn and discard transport-buffered audio on
        // failure as well as explicit stop. Cleanup below may suspend at .end.
        epoch = UUID()
        if let session { transport?.discardUnsentAudio(session: session) }
        #if os(iOS)
        island.end()
        macRendering = false
        handset.close()
        #endif
        dropDecoding()
        active = false
        opening = false
        audio?.close()
        audio = nil
        _ = detector.finish()
        muted = false
        pending = nil
        stage = .listening
        recording = false
        yielding = false
        overlapped = false
        lastAudible = nil
        heardMS = nil
        unverified = false
        #if os(iOS)
        nanoLoaded = false
        #endif
        cut = false
        speaking = false
        level = 0
        status = "Ready"
    }
}
