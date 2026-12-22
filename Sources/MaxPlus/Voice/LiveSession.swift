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

    init(microphoneAccess: @escaping @MainActor () async -> Bool = {
        await AVCaptureDevice.requestAccess(for: .audio)
    }) {
        self.microphoneAccess = microphoneAccess
    }
    @ObservationIgnored private var detector = TurnDetector()
    @ObservationIgnored private var audio: DuplexAudio?
    @ObservationIgnored private var pending: Data?
    @ObservationIgnored private var cut = false
    @ObservationIgnored private var epoch = UUID()
    @ObservationIgnored private var stage = LivePacket.Stage.listening
    private var session: UUID?
    var closing: Bool { session != nil && !active && !opening }
    @ObservationIgnored private weak var transport: (any LiveTransport)?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var lastMeter = ContinuousClock.now

    #if os(iOS)
    @ObservationIgnored private var decoding: Task<Void, Never>?
    @ObservationIgnored private var transcript: String?
    @ObservationIgnored private var useNano = false
    @ObservationIgnored private var useSpeaker = false
    @ObservationIgnored private var inputTiming = VoicePlacement.Timing()
    @ObservationIgnored private var placement = VoicePlacement(input: false, output: false)

    private func plan(_ packet: LivePacket) {
        let goal = VoicePlacement.Goal(rawValue: packet.placementGoal ?? "") ?? .automatic
        placement = .current(goal: goal, macPressure: packet.macPressure ?? false,
                             nano: useNano, phonon: useSpeaker,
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
        #if os(iOS)
        if decoding != nil { return true }
        #endif
        return speaking || rendering || stage != .listening || pending != nil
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
                let io = DuplexAudio()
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
                status = "Listening"
                #if os(iOS)
                useNano = phoneInput && initial.acceptsTranscript == true && PhoneNano.installed
                useSpeaker = allowPhone
                plan(initial)
                if placement.input {
                    Task { [weak self] in
                        await PhoneNano.shared.warm(authorized: { [weak self] in
                            self?.session == id && self?.active == true && self?.placement.input == true
                        })
                    }
                }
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
                        #if os(iOS)
                        if let words = transcript {
                            transcript = nil
                            action = .transcript(words)
                        } else {
                            pcm = buffer
                            action = .audio(buffer.count)
                        }
                        #else
                        pcm = buffer
                        action = .audio(buffer.count)
                        #endif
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
                        #if os(iOS)
                        decoding?.cancel()
                        decoding = nil
                        transcript = nil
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
        else if pending != nil || stage == .transcribing { status = "Transcribing" }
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
        for event in detector.feed(data, replying: canInterrupt) {
            switch event {
            case .duck: audio?.duck(true)
            case .resume: audio?.duck(false)
            case .onset:
                notice = nil
                if canInterrupt { interrupt() }
                audio?.duck(false)
                recording = true
                refresh()
            case .phrase(let bytes):
                acceptPhrase(bytes)
                recording = false
                refresh()
            }
        }
        if lastMeter.duration(to: .now) > .milliseconds(42) {
            level = detector.level
            lastMeter = .now
        }
    }

    private func acceptPhrase(_ pcm: Data) {
        #if os(iOS)
        if placement.input, PhoneNano.available {
            let owner = epoch
            decoding = Task {
                let start = ProcessInfo.processInfo.systemUptime
                let words = try? await PhoneNano.shared.transcript(pcm, authorized: { [weak self] in
                    self?.epoch == owner && self?.active == true && self?.placement.input == true
                })
                guard !Task.isCancelled, owner == epoch, active else { return }
                decoding = nil
                if words != nil {
                    inputTiming.record(seconds: ProcessInfo.processInfo.systemUptime - start, bytes: pcm.count)
                }
                transcript = words
                pending = pcm
                refresh()
            }
            return
        }
        #endif
        pending = pcm
    }

    func interrupt() {
        #if os(iOS)
        decoding?.cancel()
        decoding = nil
        transcript = nil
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
        recording = false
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
        decoding?.cancel()
        decoding = nil
        transcript = nil
        handset.close()
        #endif
        active = false
        opening = false
        audio?.close()
        audio = nil
        _ = detector.finish()
        muted = false
        pending = nil
        stage = .listening
        recording = false
        cut = false
        speaking = false
        level = 0
        status = "Ready"
    }
}
