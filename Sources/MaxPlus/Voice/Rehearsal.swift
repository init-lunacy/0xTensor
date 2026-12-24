#if DEBUG
import AppKit
import CryptoKit

/// Runs a real call in a simulated room: recorded speech goes in, the reply comes out,
/// and part of it leaks back into the microphone. Nothing is played or captured, and
/// chats go to a temporary folder. Usage: `--rehearse-call script.txt`. Each line is one of
///   ask a.wav [pauseMS b.wav]   wait for quiet, then speak
///   over 1500 a.wav             speak 1500 ms after the reply is first heard
@MainActor enum Rehearsal {
    static var script: URL? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--rehearse-call"), i + 1 < args.count else { return nil }
        return URL(filePath: args[i + 1])
    }

    static func main(_ script: URL) {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task {
            do { try await run(script) } catch { print("FAILED", error) }
            exit(0)
        }
        NSApplication.shared.run()
    }

    private static func run(_ script: URL) async throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        let options = ProcessInfo.processInfo.environment
        let scratch = FileManager.default.temporaryDirectory.appending(path: "rehearsal-\(UUID().uuidString)")
        let suite = "rehearsal-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: scratch) }
        let store = Workspace(vault: Vault(folder: scratch, key: SymmetricKey(size: .bits256)),
                              selections: SelectionStore(url: scratch.appending(path: "Selection.json"), defaults: defaults),
                              phone: PhoneHost(defaults: defaults), voice: VoiceCenter(defaults: defaults))
        store.voice.transcription.kind = .nano
        // Join the engine that is already running. Starting one here would verify every weight first.
        store.locked = false
        store.ready = true
        guard let engine = options["ENGINE"] else { throw LiveFailure("Set ENGINE to the installed engine folder.") }
        try await store.engine.connectInstallation(URL(filePath: engine), selected: nil)
        if !store.engine.online { store.engine.start(Profile()) }
        for _ in 0..<200 where !store.readyForModel { try await Task.sleep(for: .milliseconds(100)) }
        guard store.readyForModel else {
            throw LiveFailure("Engine unavailable: \(store.engine.phase), accepts \(store.acceptsCommands), \(store.engine.root.path)")
        }
        print("engine ready")
        store.voice.transcription.prepareNano()
        for _ in 0..<900 where !store.voice.transcription.prepared { try await Task.sleep(for: .milliseconds(50)) }
        let room = Room(leak: Float(options["LEAK"] ?? "0.02") ?? 0, burst: Float(options["BURST"] ?? "0") ?? 0)
        let call = LiveSession(microphoneAccess: { true }, audio: { room })
        let link: any LiveTransport = options["DISTANCE"] == nil ? store : Distance(store)
        call.start(using: link, open: .open(thread: nil, last: nil, model: store.phoneModelID,
            route: store.voice.transcription.plan.identifier, voice: .phonon), pauseMS: 640)
        for _ in 0..<200 where !call.active { try await Task.sleep(for: .milliseconds(25)) }
        guard call.active else { throw LiveFailure(call.notice ?? "The call did not start.") }
        let watch = Task {
            var last = "", heard = "", engine = "", reply = "", notice: String?
            while !Task.isCancelled {
                if call.status != last { last = call.status; room.log("status \(last)") }
                if call.notice != notice { notice = call.notice; if let notice { room.log("notice \"\(notice)\"") } }
                if call.heard != heard { heard = call.heard; if !heard.isEmpty { room.log("heard \"\(heard)\"") } }
                if let stats = store.engine.stats {
                    let now = "memory \(stats.memory_pressure ?? "?") weights \(stats.weights.released ? "released" : stats.weights.restoring ? "restoring" : "loaded")"
                        + " route \(MacSpeechMode.choose(voice: .phonon, stats: stats, system: store.voice.systemPressure))"
                        + " early \(SpeechOverlap.allowed(voice: .phonon, profile: store.engine.profile, stats: stats))"
                    if now != engine { engine = now; room.log(now + " spare \((stats.memory_governor?.host_headroom_bytes ?? 0) >> 20) MB") }
                }
                if let turn = store.library.chats.first(where: { $0.id == call.thread })?.turns.last {
                    let now = turn.id.uuidString + (turn.answer.isEmpty ? " asked" : turn.state == .sending ? " first words" : " \(turn.state.rawValue), \(turn.answer.count) characters")
                    if now != reply { reply = now; room.log("model" + now.dropFirst(36)) }
                }
                if !call.active { room.log("call ended: \(call.notice ?? "-")"); return }
                try? await Task.sleep(for: .milliseconds(4))
            }
        }
        let folder = script.deletingLastPathComponent()
        for line in try String(contentsOf: script, encoding: .utf8).split(separator: "\n") {
            let words = line.split(separator: " ").map(String.init)
            if words[0] == "ask" {
                try await room.settle(call)
                room.log("--- \(line)")
                try room.speak(Array(words.dropFirst(1)), folder)
            } else if words[0] == "over", let delay = Int(words[1]) {
                try await room.waitForReply()
                try await Task.sleep(for: .milliseconds(delay))
                room.log("--- \(line)")
                try room.speak([words[2]], folder)
            }
        }
        try await room.settle(call)
        watch.cancel()
        call.stop()
        try await Task.sleep(for: .milliseconds(400))
        for turn in store.library.chats.flatMap(\.turns) {
            print("TURN", turn.state.rawValue, "| Q:", turn.question, "| A:", turn.answer, "| HEARD:", turn.heard ?? "all")
        }
        try room.save(folder.appending(path: script.deletingPathExtension().lastPathComponent + ".out.wav"))
    }

    /// A paired phone that cannot transcribe: the same host rules, plus the trip over Wi-Fi.
    private final class Distance: LiveTransport {
        let store: Workspace
        init(_ store: Workspace) {
            self.store = store
            store.phone.settings.access.scope = .current
        }
        func discardUnsentAudio(session: UUID) {}
        func exchange(_ request: LiveRequest, pcm: Data?) async throws -> LivePacket {
            try await Task.sleep(for: .milliseconds(12 + (pcm?.count ?? 0) / 4000))
            return try store.live.handle(request, pcm: pcm, in: store, phone: true)
        }
    }

    private final class Room: CallAudio {
        private(set) var queued = 0
        private var played = 0
        var playedMS: Int { played / 24 }
        var transition: (@MainActor (LiveCallFailure.Stage) -> Void)?
        private var speaker: [[Float]] = [], position = 0
        private var volume: Float = 1, held = false
        private var voice: [Float] = [], spoken = 0
        private var left: [Float] = [], right: [Float] = [] // The person and the reply, at 24 kHz.
        private var clock: Task<Void, Never>?
        private let leak, burst: Float
        private var replyStart: Int?
        private var lastSound = 0, lastSpoken: Int?
        private let began = ContinuousClock.now

        init(leak: Float, burst: Float) { self.leak = leak; self.burst = burst }
        private var now: Int { left.count / 24 }
        func log(_ text: String) { print(String(format: "%7d", now), text) }

        func start(input: @escaping @MainActor @Sendable (Result<Data, LiveCallFailure>) -> Void) throws {
            clock = Task {
                var next = ContinuousClock.now
                while !Task.isCancelled {
                    next = next.advanced(by: .milliseconds(20))
                    try? await Task.sleep(until: next, clock: .continuous)
                    tick(input)
                }
            }
        }

        private func tick(_ input: @MainActor (Result<Data, LiveCallFailure>) -> Void) {
            var out = [Float](repeating: 0, count: 480), i = 0
            while !held, i < 480, let buffer = speaker.first {
                out[i] = buffer[position] * volume
                i += 1; position += 1
                if position == buffer.count { speaker.removeFirst(); position = 0; queued -= 1; played += buffer.count; transition?(.playbackCompleted) }
            }
            let loud = out.contains { abs($0) > 0.01 }
            if loud {
                if replyStart == nil {
                    replyStart = now
                    log("REPLY HEARD" + (lastSpoken.map { "  +\(now - $0) ms after speech ended" } ?? ""))
                    lastSpoken = nil
                }
                lastSound = now
            }
            var mic = [Float](repeating: 0, count: 480)
            for i in 0..<480 where spoken < voice.count { mic[i] = voice[spoken]; spoken += 1 }
            if !voice.isEmpty, spoken >= voice.count { voice = []; spoken = 0; lastSpoken = now + 20; log("speech ended") }
            left += mic; right += out
            // Early in a reply the canceller is still adapting, as seen on a real phone.
            let age = replyStart.map { now - $0 } ?? 0
            let gain = (500..<800).contains(age) && burst > 0 ? burst : leak
            var pcm = Data(capacity: 640)
            for i in 0..<320 { // 24 to 16 kHz
                let at = Float(i) * 1.5, j = Int(at), f = at - Float(j), k = min(479, j + 1)
                let x = (mic[j] + out[j] * gain) * (1 - f) + (mic[k] + out[k] * gain) * f + Float.random(in: -0.0008...0.0008)
                withUnsafeBytes(of: Int16(max(-1, min(1, x)) * 32767).littleEndian) { pcm.append(contentsOf: $0) }
            }
            input(.success(pcm))
        }

        func speak(_ parts: [String], _ folder: URL) throws {
            replyStart = nil
            for part in parts {
                if let pause = Int(part) { voice += [Float](repeating: 0, count: pause * 24); continue }
                let file = try Data(contentsOf: folder.appending(path: part)) // 24 kHz mono PCM16 WAV
                guard let data = file.range(of: Data("data".utf8)) else { throw LiveFailure("Not a WAV file: \(part)") }
                voice += Data(file[(data.upperBound + 4)...]).withUnsafeBytes { $0.bindMemory(to: Int16.self).map { Float($0) / 32768 } }
            }
        }
        func waitForReply() async throws {
            for _ in 0..<2000 where replyStart == nil || !voice.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        }
        /// Quiet for 900 ms with nothing left to say.
        func settle(_ call: LiveSession) async throws {
            var quiet = 0, waited = 0
            while quiet < 90, waited < 4000 {
                try await Task.sleep(for: .milliseconds(10)); waited += 1
                let idle = voice.isEmpty && queued == 0 && ["Listening", "Ready"].contains(call.status) && now - lastSound > 300
                quiet = idle ? quiet + 1 : 0
            }
        }

        func play(_ data: Data) throws {
            queued += 1
            speaker.append(data.withUnsafeBytes { $0.bindMemory(to: Int16.self).map { Float($0) / 32768 } })
            transition?(.playbackQueued)
        }
        func beginReply() { played = 0; replyStart = nil }
        func duck(_ enabled: Bool) { volume = enabled ? 0.5 : 1; log("duck \(enabled)") }
        func hold(_ enabled: Bool) { if held != enabled { log(enabled ? "HOLD" : "RESUME") }; held = enabled }
        func cut() { if queued > 0 { log("CUT after \(playedMS) ms") }; speaker = []; position = 0; queued = 0; held = false; volume = 1 }
        func close() { clock?.cancel(); cut() }

        func save(_ url: URL) throws {
            var pcm = Data()
            for (a, b) in zip(left, right) { for x in [a, b] { withUnsafeBytes(of: Int16(max(-1, min(1, x)) * 32767).littleEndian) { pcm.append(contentsOf: $0) } } }
            var file = Data("RIFF".utf8)
            func number<T: FixedWidthInteger>(_ n: T) { withUnsafeBytes(of: n.littleEndian) { file.append(contentsOf: $0) } }
            number(UInt32(pcm.count + 36)); file.append(Data("WAVEfmt ".utf8))
            number(UInt32(16)); number(UInt16(1)); number(UInt16(2)); number(UInt32(24000)); number(UInt32(96000)); number(UInt16(4)); number(UInt16(16))
            file.append(Data("data".utf8)); number(UInt32(pcm.count)); file.append(pcm)
            try file.write(to: url)
        }
    }
}
#endif
