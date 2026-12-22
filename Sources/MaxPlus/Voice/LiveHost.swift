import Foundation

/// One call owns its own audio queue, model binding and interruptible generation.
@MainActor final class LiveHost {
    private let factory: (LiveVoice, MacSpeechMode) throws -> any LiveSpeech
    private weak var store: Workspace?
    private var renderer: (any LiveSpeech)?
    private var rendererMode: MacSpeechMode?
    private var nativeFailed = false
    private var transcriptionTiming = VoicePlacement.Timing()
    private var packet: LivePacket?
    private var model = "", route = ""
    private var remote = false
    private var last: UUID?
    private var turn: UUID?
    private var revision = UUID()
    private var job: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private enum Output { case pcm(Data, MacSpeechMode), clause(String, UUID?) }
    private var handoff = SpeechHandoff()
    private var chunks: [Output] = []
    private var selected = LiveVoice.phonon
    private var rendering = false
    private var ledger = SpokenLedger()
    private var voiced: UUID?
    /// The first turn of this call, which carries the instructions for all of it.
    private(set) var opened: UUID?
    private var waking: Task<Void, Never>?
    /// They just talked over a reply, so a bare "stop" is about that reply.
    private var cutOff = false
    private var wake: AsyncStream<Void>.Continuation?

    // Wake only the owning call. The latest chat snapshot and queue are authoritative,
    // so multiple changes during synthesis need just one pending notification.
    func replyChanged(_ id: UUID) {
        if id == turn { wake?.yield(()) }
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

    var active: Bool { packet != nil }

    init(factory: @escaping (LiveVoice, MacSpeechMode) throws -> any LiveSpeech = { try CPUVoice($0, mode: $1) }) {
        self.factory = factory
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

    func close(phoneOnly: Bool = false) {
        if phoneOnly && !remote { return }
        interrupt()
        releaseRenderer()
        waking?.cancel()
        waking = nil
        store?.voice.transcription.release()
        nativeFailed = false
        opened = nil
        cutOff = false
        expiry?.cancel()
        expiry = nil
        packet = nil
        store = nil
    }

    private func interrupt() {
        revision = UUID()
        wake?.finish()
        wake = nil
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
                  !remote || thread != store.temporaryID, chat.turns.last?.id == last,
                  !chat.turns.contains(where: { !$0.attachments.isEmpty })
            else { throw LiveFailure("This chat changed or contains files. Open a text chat to continue.") }
        } else if last != nil { throw LiveFailure("Reopen the conversation.") }
    }

    func permitsUpload(_ request: LiveRequest, count: Int, in store: Workspace) -> Bool {
        remote && packet?.session == request.session && packet?.stage == .listening &&
        count <= 60 * 32000 && SpeechPCM.permits(count) && (try? validate(store)) != nil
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
            last = after
            selected = voice
            packet = LivePacket(session: request.session, thread: thread, acceptsTranscript: phone)
            do {
                try validate(store)
                if voice != .phonon { try prepare(.pack) }
            } catch { close(); throw error }
            store.voice.transcription.hold()
            waking = store.engine.wake()
        }
        guard let current = packet, current.session == request.session, phone == remote else {
            throw LiveFailure("Voice session ended.")
        }
        if case .end = request.action { close(); return LivePacket(session: request.session, thread: current.thread) }
        do { try validate(store) } catch { close(); throw error }
        expiry?.cancel()
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(10)) } catch { return }
            self?.close()
        }
        if !rendering, rendererMode == .streamed, route(store) != .streamed { releaseRenderer() }
        var output: Output?
        switch request.action {
        case .open: break
        case .interrupt:
            let finished = turn == nil, cut = voiced, played = request.heardMS
            interrupt()
            cutOff = played != nil
            if let played, let cut, let thread = packet?.thread {
                let heard = ledger.heard(played)
                if !(finished && heard.all) { store.noteHeard(heard.text, turn: cut, in: thread) }
            }
            voiced = nil
        case .poll(let receive):
            do { try handoff.poll(request.receipt) }
            catch { close(); throw error }
            if request.receipt != nil { wake?.yield(()) }
            if receive && !chunks.isEmpty {
                output = chunks.removeFirst()
                wake?.yield(())
            }
        case .audio, .transcript:
            let words: String?
            switch request.action {
            case .audio(let count):
                guard let pcm, pcm.count == count, SpeechPCM.permits(count), count <= 60 * 32000 else {
                    throw LiveFailure("Invalid voice input.")
                }
                words = nil
            case .transcript(let text):
                guard pcm == nil, !remote || store.phoneControls.dictation,
                      text.utf8.count <= 8000, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else { throw LiveFailure("Invalid transcript.") }
                words = text
            default: throw LiveFailure("Unknown voice input.")
            }
            guard current.stage == .listening, !store.busy, !store.voice.active else {
                throw LiveFailure("Voice input unavailable. Wait for the current reply to finish.")
            }
            interrupt()
            voiced = nil // Nothing of this turn has been spoken, and the last one is settled.
            packet?.stage = .transcribing
            packet?.heard = ""
            packet?.answer = ""
            let token = revision
            let target = SpeechRoute.select(remote: remote, voice: selected, offered: request.localSpeech)
            if target == .handset { releaseRenderer() }
            // Load the voice while the model thinks. A failure surfaces when it is needed.
            else if route(store) == .streamed { try? prepare(.streamed) }
            let resumable = request.localSpeech == SpeechRoute.capability
            let cutOff = self.cutOff
            self.cutOff = false
            let doubted = request.overlapped == true ? ledger.heard(.max).text : nil
            job = Task { [weak self] in
                await self?.respond(pcm, words: words, token: token, route: target, resumable: resumable, doubted: doubted, cutOff: cutOff)
            }
        case .end: break
        }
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

    private func respond(_ pcm: Data?, words: String?, token: UUID, route target: SpeechRoute, resumable: Bool,
                         doubted: String?, cutOff: Bool) async {
        var target = target
        guard let store, token == revision else { return }
        do {
            let service = store.voice.transcription
            let text: String
            if let words { text = words }
            else if let pcm {
                let start = ProcessInfo.processInfo.systemUptime
                text = try await service.transcribe(pcm, using: service.plan)
                if token == revision {
                    transcriptionTiming.record(seconds: ProcessInfo.processInfo.systemUptime - start, bytes: pcm.count)
                }
            }
            else { throw LiveFailure("Missing voice input.") }
            await waking?.value
            try Task.checkCancellation()
            try validate(store)
            guard token == revision, !store.busy, text.utf8.count <= 8000 else {
                throw LiveFailure("The Mac is busy or this turn is too long.")
            }
            // The phone heard something over the last reply. Its own voice is not a turn.
            if let doubted, Interruption.judge(text, reply: doubted) == .echo {
                packet?.stage = .listening
                job = nil
                return
            }
            if cutOff, Interruption.hushes(text) {
                packet?.stage = .listening
                job = nil
                return
            }
            packet?.heard = text
            packet?.stage = .thinking
            // Hidden reasoning is silence on a call, so spoken turns never request it.
            let question = Turn(question: text, mode: .local, effort: .none)
            turn = question.id
            voiced = question.id
            opened = opened ?? question.id
            ledger = SpokenLedger()
            last = question.id
            let signals = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
            wake = signals.continuation
            defer {
                signals.continuation.finish()
                if revision == token { wake = nil }
            }
            var changes = signals.stream.makeAsyncIterator()
            let early = target == .handset || permitsOverlap(store)
            let destination = store.beginVoiceTurn(
                thread: packet?.thread, turn: question, remote: remote, earlySpeech: early)
            packet?.thread = destination
            var clauses = SpokenClauses()
            var resume: (line: String, samples: Int)?
            while token == revision {
                try Task.checkCancellation()
                try validate(store)
                guard let answer = store.library.chats.first(where: { $0.id == destination })?.turns.last,
                      answer.id == question.id, answer.state != .failed, answer.state != .stopped else {
                    throw LiveFailure("Reply stopped. You can speak again.")
                }
                packet?.answer = String(answer.answer.suffix(1800))
                let line: String?
                if chunks.count >= (target == .host ? 4 : 2) {
                    line = nil
                } else if let resume {
                    // Never start competing Mac synthesis during generation on failover.
                    line = answer.state == .complete ? resume.line : nil
                } else if answer.state == .complete {
                    // The fallback voice finishes a whole line before any of it plays, so keep those short.
                    line = target == .host && route(store) == .pack
                        ? clauses.next(answer.answer, final: true) : clauses.passage(answer.answer)
                    if line == nil { break }
                } else {
                    line = early && (target == .handset || permitsOverlap(store)) ? clauses.opening(answer.answer) : nil
                }
                if let line {
                    if resume == nil { ledger.add(line) }
                    if target == .handset {
                        let result = try await deliver(line, resumable: resumable, token: token, signals: signals.stream)
                        if case .resume(let samples) = result {
                            target = .host
                            resume = (line, samples)
                            packet?.stage = .thinking
                        }
                    } else {
                        try prepare(route(store))
                        try await speak(line, for: answer, skipping: resume?.samples ?? 0,
                                        token: token, signals: signals.stream)
                        resume = nil
                    }
                } else {
                    guard await changes.next() != nil else { return }
                }
            }
            if revision == token { packet?.stage = .listening; turn = nil; job = nil }
        } catch {
            guard revision == token else { return }
            let message = (error as? LiveFailure)?.errorDescription ?? (error as? VoiceFailure)?.message ??
                "Couldn’t hear that clearly. Please try again."
            interrupt()
            packet?.notice = message
        }
    }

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
            guard let current = store.library.chats.first(where: { $0.id == packet?.thread })?.turns.last,
                  current.id == answer.id, current.state != .failed, current.state != .stopped,
                  current.answer.hasPrefix(answer.answer) else {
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
