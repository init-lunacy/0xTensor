import AVFoundation
import Observation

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

    // The call.
    @ObservationIgnored private let microphoneAccess: @MainActor () async -> Bool
    @ObservationIgnored private let makeAudio: @MainActor () -> any CallAudio
    private var session: UUID?
    var closing: Bool { session != nil && !active && !opening }
    @ObservationIgnored private weak var transport: (any LiveTransport)?
    @ObservationIgnored private var audio: (any CallAudio)?
    @ObservationIgnored private var loop: Task<Void, Never>?
    /// What the loop is doing, so an error can name where it happened.
    @ObservationIgnored private var operation = LiveCallFailure.Stage.microphone
    @ObservationIgnored private var stage = LivePacket.Stage.listening
    /// Changes on every interruption. Work from an older epoch is dropped.
    @ObservationIgnored private var epoch = UUID()

    // Waiting for the loop to send.
    @ObservationIgnored private var pending: Data?
    @ObservationIgnored private var transcript: String?
    /// The pending sound may be the reply's own echo, and this device could not tell.
    @ObservationIgnored private var unverified = false
    @ObservationIgnored private var cut = false
    @ObservationIgnored private var heardMS: Int?

    // Listening.
    @ObservationIgnored private var detector = TurnDetector()
    @ObservationIgnored private var lastMeter = ContinuousClock.now
    /// Counts changes between speech and quiet, so a late opinion of an old pause is ignored.
    @ObservationIgnored private var pauses = 0
    @ObservationIgnored private var decoding: Task<Void, Never>?
    // Keep the last guess after it is withdrawn. Decoders accept one job at a time,
    // so the next request waits for a cancelled one to leave.
    @ObservationIgnored private var guess: Task<String?, Never>?
    @ObservationIgnored private var guessHolds = false
    /// The reply is paused while a possible interruption is judged.
    @ObservationIgnored private var yielding = false
    /// The current phrase began over a reply, or just after one.
    @ObservationIgnored private var overlapped = false
    @ObservationIgnored private var lastAudible: ContinuousClock.Instant?

    #if os(iOS)
    @ObservationIgnored private var useNano = false
    @ObservationIgnored private var nanoLoaded = false
    @ObservationIgnored private var useSpeaker = false
    @ObservationIgnored private var inputTiming = VoicePlacement.Timing()
    @ObservationIgnored private var placement = VoicePlacement(input: false, output: false)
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

    init(microphoneAccess: @escaping @MainActor () async -> Bool = {
        await AVCaptureDevice.requestAccess(for: .audio)
    }, audio: @escaping @MainActor () -> any CallAudio = { DuplexAudio() }) {
        self.microphoneAccess = microphoneAccess
        makeAudio = audio
    }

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
        loop = Task { await run(id, over: transport, open: open, allowPhone: allowPhone, phoneInput: phoneInput) }
    }

    /// One call, from permission to hanging up.
    private func run(_ id: UUID, over transport: any LiveTransport, open: LiveRequest.Action,
                     allowPhone: Bool, phoneInput: Bool) async {
        var opened = false
        do {
            operation = .microphone
            let allowed = await microphoneAccess()
            try Task.checkCancellation()
            guard allowed else { throw LiveCallFailure(stage: .microphone, category: .denied) }
            lastTransition = .microphone
            operation = .open
            let initial = try await transport.exchange(.init(session: id, action: open), pcm: nil)
            opened = true
            guard initial.session == id else { throw LiveCallFailure(stage: .open, side: .unknown, category: .invalidPacket) }
            lastTransition = .open
            thread = initial.thread
            try Task.checkCancellation()
            let io = try startAudio(for: id)
            active = true
            opening = false
            Task { await SmartTurn.shared.prepare() }
            status = "Listening"
            #if os(iOS)
            beginPhoneWork(initial, open: open, input: phoneInput, output: allowPhone)
            #endif
            try await converse(id, over: transport, open: open, on: io)
        } catch {
            if !Task.isCancelled {
                let issue = LiveCallFailure.capture(error, at: operation)
                failure = issue
                notice = (error as? LiveFailure)?.errorDescription ?? issue.recovery
            }
        }
        stopAudio()
        if opened { _ = try? await transport.exchange(.init(session: id, action: .end), pcm: nil) }
        session = nil
        loop = nil
    }

    private func startAudio(for id: UUID) throws -> any CallAudio {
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
        return io
    }

    // MARK: Talking to the host

    /// Send what is waiting, or poll for more of the reply, until the call ends.
    private func converse(_ id: UUID, over transport: any LiveTransport, open: LiveRequest.Action,
                          on io: any CallAudio) async throws {
        var lastExchange = ContinuousClock.now
        while !Task.isCancelled {
            let flow = SpeechFlow(rendering: rendering, returning: returning, queued: io.queued)
            let interval = stage == .listening && !rendering ? 960 : flow.intervalMS
            let due = receiptReady || lastExchange.duration(to: .now) >= .milliseconds(interval)
            guard let (action, pcm) = takePending() ?? (due ? (.poll(receive: flow.receive), nil) : nil) else {
                refresh()
                let delay = rendering ? 12 : min(40, interval)
                try await Task.sleep(until: min(lastExchange.advanced(by: .milliseconds(interval)),
                                                ContinuousClock.now.advanced(by: .milliseconds(delay))),
                                     clock: .continuous)
                continue
            }
            let owner = epoch
            let request = describe(action, for: id, on: io)
            operation = .exchange
            let packet = try await transport.exchange(request, pcm: pcm)
            lastExchange = .now
            guard packet.session == id else { throw LiveCallFailure(stage: .exchange, side: .unknown, category: .invalidPacket) }
            lastTransition = .exchange
            thread = packet.thread
            try Task.checkCancellation()
            guard owner == epoch else { continue }
            try receive(packet, for: id, open: open, on: io)
        }
    }

    /// An interruption goes first, then a finished phrase.
    private func takePending() -> (LiveRequest.Action, Data?)? {
        if cut {
            cut = false
            return (.interrupt, nil)
        }
        guard let pcm = pending else { return nil }
        pending = nil
        stage = .transcribing
        guard let words = transcript else { return (.audio(pcm.count), pcm) }
        transcript = nil
        return (.transcript(words), nil)
    }

    private func describe(_ action: LiveRequest.Action, for id: UUID, on io: any CallAudio) -> LiveRequest {
        var request = LiveRequest(session: id, action: action)
        switch action {
        case .interrupt:
            request.heardMS = heardMS
            heardMS = nil
        case .audio, .transcript:
            if case .audio = action { request.overlapped = unverified ? true : nil }
            io.beginReply()
            #if os(iOS)
            request.localSpeech = placement.output ? handset.offer() : nil
            #endif
        case .poll:
            #if os(iOS)
            request.receipt = handset.takeReceipt()
            #endif
        case .open, .end: break
        }
        #if os(iOS)
        refresh()
        #endif
        return request
    }

    private func receive(_ packet: LivePacket, for id: UUID, open: LiveRequest.Action, on io: any CallAudio) throws {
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

    // MARK: Listening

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
                pauses += 1
                weigh(bytes)
            case .continued:
                pauses += 1
                withdrawGuess()
            case .phrase(let bytes):
                pauses += 1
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
        let moment = pauses
        Task {
            let finished = await SmartTurn.shared.finished(pcm)
            guard moment == pauses, active, recording else { return }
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

    /// A phrase ended. Unless it proves to be echo or a "yeah", hand it to the loop as a turn.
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
            let mayBeEcho = (contested || overlapped)
                && Interruption.mayBeEcho(spokenMS: spoken, playing: contested, reply: answer)
            if contested || overlapped {
                let verdict: Interruption
                if let words {
                    verdict = .judge(words, reply: answer, mayBeEcho: mayBeEcho)
                } else if contested, spoken < Interruption.unclearMS {
                    // Usually the speaker. Raise the bar for the next one.
                    verdict = .acknowledgment
                    detector.learnEcho()
                } else {
                    verdict = .claim
                }
                // After the reply has finished, even a short "yeah" is a turn.
                if verdict == .echo || contested && verdict != .claim { carryOn(after: verdict); return }
                if contested, yielding { interrupt(keepingPhrase: recording) }
            }
            transcript = words.flatMap { $0.isEmpty ? nil : $0 }
            pending = pcm
            unverified = words == nil && mayBeEcho
            refresh()
        }
    }

    // MARK: Controls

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

    #if os(iOS)
    // MARK: Work on the phone

    private func beginPhoneWork(_ initial: LivePacket, open: LiveRequest.Action, input: Bool, output: Bool) {
        useNano = input && initial.acceptsTranscript == true && PhoneNano.installed
        useSpeaker = output
        plan(initial)
        if placement.input { warmNano() }
        handset.prepare(open, allowed: placement.output)
        presence = VoicePresence(phase: .listening, muted: false)
        island.begin(presence)
        refresh()
    }

    private func plan(_ packet: LivePacket) {
        let goal = VoicePlacement.Goal(rawValue: packet.placementGoal ?? "") ?? .automatic
        placement = .current(goal: goal, macPressure: packet.macPressure ?? false,
                             nano: useNano, phonon: useSpeaker, nanoLoaded: nanoLoaded,
                             phoneRTF: inputTiming.median, macRTF: packet.macRTF)
    }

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
