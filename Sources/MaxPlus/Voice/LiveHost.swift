import Foundation

/// One call owns its own audio queue, model binding and interruptible generation.
@MainActor final class LiveHost {
    private let factory: (LiveVoice, MacSpeechMode) throws -> any LiveSpeech

    // The call. Everything here is fixed when it opens.
    private weak var store: Workspace?
    private var packet: LivePacket?
    private var model = "", route = ""
    private var remote = false
    private var selected = LiveVoice.phonon
    private var expiry: Task<Void, Never>?
    private var warming: Task<Void, Never>?

    // Its turns.
    /// Carries the instructions for the whole call.
    private(set) var firstTurn: UUID?
    private var latestTurn: UUID?
    /// The reply being generated, if any.
    private var turn: UUID?
    /// Whose words `ledger` holds, until an interruption settles them.
    private var spokenTurn: UUID?
    private var ledger = SpokenLedger()
    /// They just talked over a reply, so a bare "stop" is about that reply.
    private var cutOff = false
    private var transcriptionTiming = VoicePlacement.Timing()

    // The work in progress. A new revision disowns it.
    private var revision = UUID()
    private var job: Task<Void, Never>?
    private var changes: AsyncStream<Void>.Continuation?

    // Speech on its way out.
    private enum Output { case pcm(Data, MacSpeechMode), clause(String, UUID?) }
    private var chunks: [Output] = []
    private var handoff = SpeechHandoff()
    private var renderer: (any LiveSpeech)?
    private var rendererMode: MacSpeechMode?
    private var rendering = false
    private var nativeFailed = false
    /// Talking is not typing. Without this the display sleeps mid-call and iPhone sharing stops.
    private var awake: (any NSObjectProtocol)?

    var active: Bool { packet != nil }

    init(factory: @escaping (LiveVoice, MacSpeechMode) throws -> any LiveSpeech = { try CPUVoice($0, mode: $1) }) {
        self.factory = factory
    }

    // MARK: Requests

    func handle(_ request: LiveRequest, pcm: Data?, in store: Workspace, phone: Bool) throws -> LivePacket {
        if case let .open(thread, after, model, route, voice) = request.action {
            guard NanoProvider.installed, store.voice.transcription.kind == .nano else {
                throw LiveFailure("Choose Cohere Transcribe 2 Nano under Mac Settings → Voice.")
            }
            guard !active else {
                throw LiveFailure(remote ? "End the iPhone call first." : "End the Mac call first.")
            }
            guard !store.busy else { throw LiveFailure("Wait for the current reply to finish.") }
            guard !store.voice.active, !store.voice.transcription.running else {
                throw LiveFailure("Finish dictation or read aloud before starting a call.")
            }
            self.store = store
            self.model = model
            self.route = route
            remote = phone
            latestTurn = after
            selected = voice
            packet = LivePacket(session: request.session, thread: thread, acceptsTranscript: phone)
            do {
                try validate(store)
                if voice != .phonon { try prepare(.pack) }
            } catch { close(); throw error }
            awake = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Live voice call")
            // Load what the first turn needs while the person is still speaking.
            store.voice.transcription.hold()
            warming = store.engine.wake()
            explainSlowStart(of: request.session)
        }
        guard let current = packet, current.session == request.session, phone == remote else {
            throw LiveFailure("Voice session ended.")
        }
        if case .end = request.action { close(); return LivePacket(session: request.session, thread: current.thread) }
        do { try validate(store) } catch { close(); throw error }
        expireUnlessPolled()
        if !rendering, rendererMode == .streamed, route(store) != .streamed { releaseRenderer() }

        var output: Output?
        switch request.action {
        case .open, .end: break
        case .interrupt: settleInterruption(heardMS: request.heardMS, in: store)
        case .poll(let receive): output = try poll(request.receipt, receive: receive)
        case .audio(let count):
            guard let pcm, pcm.count == count, SpeechPCM.permits(count), count <= 60 * 32000 else {
                throw LiveFailure("Invalid voice input.")
            }
            try beginTurn(.audio(pcm), for: request, in: store)
        case .transcript(let text):
            guard pcm == nil, !remote || store.phoneControls.dictation,
                  text.utf8.count <= 8000, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw LiveFailure("Invalid transcript.") }
            try beginTurn(.words(text), for: request, in: store)
        }
        return try reply(with: output, in: store)
    }

    /// Loading speech recognition can take half a minute after macOS discards it.
    private func explainSlowStart(of session: UUID) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, packet?.session == session, let store, !store.voice.transcription.ready else { return }
            packet?.notice = "Speech recognition is loading. This can take up to 30 seconds."
        }
    }

    private func expireUnlessPolled() {
        expiry?.cancel()
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(10)) } catch { return }
            self?.close()
        }
    }

    /// Stop the reply and record how much of it was heard, so the next turn can say so.
    private func settleInterruption(heardMS: Int?, in store: Workspace) {
        let finished = turn == nil
        interrupt()
        cutOff = heardMS != nil
        if let heardMS, let spokenTurn, let thread = packet?.thread {
            let heard = ledger.heard(heardMS)
            if !(finished && heard.all) { store.noteHeard(heard.text, turn: spokenTurn, in: thread) }
        }
        spokenTurn = nil
    }

    private func poll(_ receipt: SpeechReceipt?, receive: Bool) throws -> Output? {
        do { try handoff.poll(receipt) } catch { close(); throw error }
        if receipt != nil { changes?.yield(()) }
        guard receive, !chunks.isEmpty else { return nil }
        defer { changes?.yield(()) }
        return chunks.removeFirst()
    }

    private func reply(with output: Output?, in store: Workspace) throws -> LivePacket {
        guard var result = packet else { throw LiveFailure("Voice session ended.") }
        if remote {
            result.placementGoal = VoicePlacement.Goal.selected.rawValue
            result.macPressure = route(store) != .streamed
            result.macRTF = transcriptionTiming.median
        }
        result.renderingOnMac = rendering ? true : nil
        switch output {
        case .pcm(let data, let mode):
            result.pcm = data
            result.macVoice = mode
        case .clause(let text, let id):
            if let id { try handoff.deliver(id) }
            result.clause = text
            result.clauseID = id
        case nil: break
        }
        if !chunks.isEmpty { result.stage = .speaking }
        packet?.notice = nil
        return result
    }

    // MARK: One turn

    private struct Utterance {
        enum Input { case audio(Data), words(String) }
        let input: Input
        let route: SpeechRoute
        let resumable: Bool
        /// The last reply, if this sound may be its echo.
        let echoOf: String?
        let cutOff: Bool

        /// The reply's own voice is not a turn, and neither is asking it to be quiet.
        func needsNoReply(_ text: String) -> Bool {
            if let echoOf, Interruption.judge(text, reply: echoOf) == .echo { return true }
            return cutOff && Interruption.asksForQuiet(text)
        }
    }

    private func beginTurn(_ input: Utterance.Input, for request: LiveRequest, in store: Workspace) throws {
        guard packet?.stage == .listening, !store.busy, !store.voice.active else {
            throw LiveFailure("Voice input unavailable. Wait for the current reply to finish.")
        }
        let said = Utterance(
            input: input, route: .select(remote: remote, voice: selected, offered: request.localSpeech),
            resumable: request.localSpeech == SpeechRoute.capability,
            echoOf: request.overlapped == true ? ledger.heard(.max).text : nil, cutOff: cutOff)
        interrupt()
        cutOff = false
        spokenTurn = nil // Nothing of this turn has been spoken, and the last one is settled.
        packet?.stage = .transcribing
        packet?.heard = ""
        packet?.answer = ""
        if said.route == .handset { releaseRenderer() }
        // Load the voice while the model thinks. A failure surfaces when it is needed.
        else if route(store) == .streamed { try? prepare(.streamed) }
        let token = revision
        job = Task { [weak self] in await self?.respond(to: said, token: token) }
    }

    private func respond(to said: Utterance, token: UUID) async {
        guard let store, token == revision else { return }
        do {
            let text = try await transcribe(said.input, token: token, in: store)
            await warming?.value
            try Task.checkCancellation()
            try validate(store)
            guard token == revision, !store.busy, text.utf8.count <= 8000 else {
                throw LiveFailure("The Mac is busy or this turn is too long.")
            }
            if !said.needsNoReply(text) { try await answer(text, to: said, token: token, in: store) }
            if revision == token { packet?.stage = .listening; turn = nil; job = nil }
        } catch {
            guard revision == token else { return }
            let message = (error as? LiveFailure)?.errorDescription ?? (error as? VoiceFailure)?.message ??
                "Couldn’t hear that clearly. Please try again."
            interrupt()
            packet?.notice = message
        }
    }

    private func transcribe(_ input: Utterance.Input, token: UUID, in store: Workspace) async throws -> String {
        switch input {
        case .words(let text): return text
        case .audio(let pcm):
            let service = store.voice.transcription
            let start = ProcessInfo.processInfo.systemUptime
            let text = try await service.transcribe(pcm, using: service.plan)
            if token == revision {
                transcriptionTiming.record(seconds: ProcessInfo.processInfo.systemUptime - start, bytes: pcm.count)
            }
            return text
        }
    }

    /// Ask the model, and voice its reply line by line as it is written.
    private func answer(_ text: String, to said: Utterance, token: UUID, in store: Workspace) async throws {
        // Hidden reasoning is silence on a call, so spoken turns never request it.
        let question = Turn(question: text, mode: .local, effort: .none)
        packet?.heard = text
        packet?.stage = .thinking
        turn = question.id
        latestTurn = question.id
        spokenTurn = question.id
        firstTurn = firstTurn ?? question.id
        ledger = SpokenLedger()

        let signals = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        changes = signals.continuation
        defer {
            signals.continuation.finish()
            if revision == token { changes = nil }
        }
        var next = signals.stream.makeAsyncIterator()
        var speaker = said.route
        let early = speaker == .handset || permitsOverlap(store)
        let thread = store.beginVoiceTurn(
            thread: packet?.thread, turn: question, remote: remote, earlySpeech: early)
        packet?.thread = thread

        var clauses = SpokenClauses()
        var resume: (line: String, samples: Int)?
        while token == revision {
            try Task.checkCancellation()
            try validate(store)
            let written = try currentReply(to: question.id, in: store)
            packet?.answer = String(written.answer.suffix(1800))
            let complete = written.state == .complete
            var line: String?
            if chunks.count >= (speaker == .host ? 4 : 2) {
                line = nil // Enough is queued.
            } else if let resume {
                // Never start competing Mac synthesis during generation on failover.
                line = complete ? resume.line : nil
            } else if complete {
                // The fallback voice finishes a whole line before any of it plays, so keep those short.
                line = speaker == .host && route(store) == .pack
                    ? clauses.next(written.answer, final: true) : clauses.passage(written.answer)
                if line == nil { return }
            } else if early, speaker == .handset || permitsOverlap(store) {
                line = clauses.opening(written.answer)
            }
            guard let line else {
                guard await next.next() != nil else { return }
                continue
            }
            if resume == nil { ledger.add(line) }
            if speaker == .handset {
                let outcome = try await deliver(line, resumable: said.resumable, token: token, signals: signals.stream)
                if case .resume(let samples) = outcome {
                    speaker = .host
                    resume = (line, samples)
                    packet?.stage = .thinking
                }
            } else {
                try prepare(route(store))
                try await speak(line, for: written, skipping: resume?.samples ?? 0, token: token, signals: signals.stream)
                resume = nil
            }
        }
    }

    private func currentReply(to question: UUID, in store: Workspace) throws -> Turn {
        guard let reply = store.library.chats.first(where: { $0.id == packet?.thread })?.turns.last,
              reply.id == question, reply.state != .failed, reply.state != .stopped else {
            throw LiveFailure("Reply stopped. You can speak again.")
        }
        return reply
    }

    // Wake only the owning call. The latest chat snapshot and queue are authoritative,
    // so multiple changes during synthesis need just one pending notification.
    func replyChanged(_ id: UUID) {
        if id == turn { changes?.yield(()) }
    }

    /// Mac calls only. Reads the phrase so far without creating a turn or touching the chat.
    func anticipate(_ pcm: Data, session: UUID) async -> String? {
        guard let store, !remote, packet?.session == session,
              pcm.count <= 60 * 32000, !store.voice.active, (try? validate(store)) != nil
        else { return nil }
        let service = store.voice.transcription
        // Cancelling a guess must never cancel the one-time model preparation.
        guard service.prepared, !service.running else { return nil }
        return try? await service.transcribe(pcm, using: service.plan)
    }

    // MARK: Speech

    private func deliver(
        _ line: String, resumable: Bool, token: UUID, signals: AsyncStream<Void>
    ) async throws -> SpeechReceipt.Outcome {
        let id = resumable ? try handoff.queue() : nil
        chunks.append(.clause(line, id))
        packet?.stage = .speaking
        guard resumable else { return .complete }
        var changes = signals.makeAsyncIterator()
        while token == revision {
            if let result = handoff.take() { return result }
            guard await changes.next() != nil else { break }
        }
        throw CancellationError()
    }

    private func speak(
        _ line: String, for answer: Turn, skipping: Int,
        token: UUID, signals: AsyncStream<Void>
    ) async throws {
        guard let renderer, let mode = rendererMode else { throw LiveFailure("Voice unavailable.") }
        rendering = true
        let recovery = renderer as? MacSpeechRecovery
        let cursor = SpeechCursor(samples: skipping)
        let enqueue: SpeechSink = { [weak self] data in
            guard let self, token == revision else { throw CancellationError() }
            // Only this producer can be waiting while a clause renders.
            var demand = signals.makeAsyncIterator()
            // A compact worker drains one bounded clause (at most 24 s of
            // PCM16) into memory, then exits even if the phone is slow.
            while mode != .compact && chunks.count >= 4 {
                guard await demand.next() != nil, token == revision else { throw CancellationError() }
            }
            guard let store else { throw CancellationError() }
            try validate(store)
            guard try currentReply(to: answer.id, in: store).answer.hasPrefix(answer.answer) else {
                throw LiveFailure("Reply stopped. You can speak again.")
            }
            packet?.stage = .speaking
            if recovery?.usingFallback == true { nativeFailed = true }
            if skipping == 0 { ledger.rendered(data.count / 2) }
            chunks.append(.pcm(data, nativeFailed ? .pack : mode))
        }
        try await renderer.render(line) { data in try await cursor.forward(data, to: enqueue) }
        try cursor.finish()
        if skipping == 0 { ledger.finishLine() }
        guard token == revision else { return }
        rendering = false
        if recovery?.usingFallback == true { nativeFailed = true }
        if mode == .compact || nativeFailed { releaseRenderer() }
    }

    private func route(_ store: Workspace) -> MacSpeechMode {
        nativeFailed ? .pack : .choose(voice: selected, stats: store.engine.stats, system: store.voice.systemPressure,
                                     loaded: rendererMode == .streamed)
    }

    private func permitsOverlap(_ store: Workspace) -> Bool {
        SpeechOverlap.enabled() &&
            route(store) != .pack &&
            SpeechOverlap.allowed(voice: selected, profile: store.engine.profile, stats: store.engine.stats)
    }

    private func releaseRenderer() {
        renderer?.close()
        renderer = nil
        rendererMode = nil
    }

    private func prepare(_ mode: MacSpeechMode) throws {
        if rendererMode == mode, renderer != nil { return }
        releaseRenderer()
        if mode == .pack {
            renderer = try factory(selected, .pack)
        } else {
            let make = factory
            renderer = try MacSpeechRecovery { try make(.phonon, $0 ? mode : .pack) }
        }
        rendererMode = mode
    }

    // MARK: Ending and access

    func close(phoneOnly: Bool = false) {
        if phoneOnly && !remote { return }
        interrupt()
        releaseRenderer()
        warming?.cancel()
        warming = nil
        store?.voice.transcription.release()
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
        nativeFailed = false
        firstTurn = nil
        cutOff = false
        expiry?.cancel()
        expiry = nil
        packet = nil
        store = nil
    }

    private func interrupt() {
        revision = UUID()
        changes?.finish()
        changes = nil
        job?.cancel()
        job = nil
        if rendering { releaseRenderer(); rendering = false }
        if let store, let turn, store.running == packet?.thread,
           store.library.chats.first(where: { $0.id == packet?.thread })?.turns.last?.id == turn {
            store.stop()
        }
        turn = nil
        chunks.removeAll()
        handoff = SpeechHandoff()
        packet?.stage = .listening
        packet?.notice = nil
    }

    private func validate(_ store: Workspace) throws {
        guard store.readyForModel else {
            throw LiveFailure("Wait for the Mac to be ready, then start voice again.")
        }
        guard store.phoneModelID == model,
              store.voice.transcription.kind == .nano, store.voice.transcription.plan.identifier == route,
              !remote || (store.phoneSpeech?.id == route && store.phoneControls.current?.id == model)
        else { throw LiveFailure("The model, voice settings or access changed. Start a new call.") }
        if let reason = store.voice.dictationLimit(pressure: store.engine.stats?.memory_pressure,
                                                  thermal: store.engine.stats?.thermal_state) {
            throw LiveFailure(reason)
        }
        if let thread = packet?.thread {
            guard let chat = store.library.chats.first(where: { $0.id == thread }),
                  !remote || thread != store.temporaryID, chat.turns.last?.id == latestTurn,
                  !chat.turns.contains(where: { !$0.attachments.isEmpty })
            else { throw LiveFailure("This chat changed or contains files. Open a text chat to continue.") }
        } else if latestTurn != nil { throw LiveFailure("Reopen the conversation.") }
    }

    func permitsUpload(_ request: LiveRequest, count: Int, in store: Workspace) -> Bool {
        remote && packet?.session == request.session && packet?.stage == .listening &&
        count <= 60 * 32000 && SpeechPCM.permits(count) && (try? validate(store)) != nil
    }
}

extension Workspace: LiveTransport {
    func discardUnsentAudio(session: UUID) {} // Local calls have no transport upload queue.

    func exchange(_ request: LiveRequest, pcm: Data?) async throws -> LivePacket {
        try live.handle(request, pcm: pcm, in: self, phone: false)
    }

    func anticipate(_ pcm: Data, session: UUID) async -> String? {
        await live.anticipate(pcm, session: session)
    }
}
