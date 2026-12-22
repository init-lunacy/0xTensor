import AVFoundation
import Observation
import Speech

@MainActor @Observable final class Dictation {
    enum State { case idle, preparing, recording, finishing }
    @ObservationIgnored private let notice = VoiceNotice()
    private(set) var state = State.idle {
        didSet {
            switch state {
            case .recording: notice.begin(.init(phase: .hearing, muted: false))
            case .finishing: notice.publish(.init(phase: macRoute == nil || localNano ? .phoneTranscription : .transcribing, muted: false))
            case .idle: notice.end()
            case .preparing: break
            }
        }
    }
    @ObservationIgnored var savePreview: ((String) -> Void)?
    private(set) var preview = "" { didSet { if !preview.isEmpty { savePreview?(preview) } } }
    func interrupted() {
        if state == .recording { finish() }
        if state == .finishing && macRoute != nil {
            issue = "Recording held on this iPhone. Retry after reconnecting."
        }
    }
    var canRetry: Bool { state == .finishing && pendingAudio != nil && issue != nil }
    func retryUpload(route: String, send: (UUID, Int) -> Void) {
        guard state == .finishing, macRoute == route, let pendingAudio else { return }
        issue = nil
        send(token, pendingAudio.count)
    }
    @ObservationIgnored private var meter = VoiceLevel()
    var level: Double { meter.value }
    var active: Bool { state != .idle }
    private(set) var macRoute: String?
    private(set) var macName: String?
    @ObservationIgnored private var transfer: ((UUID) throws -> Void)?
    @ObservationIgnored private var pendingAudio: Data?
    @ObservationIgnored private var completion: (@MainActor (String) -> Void)?
    var issue: String?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var duration: Task<Void, Never>?
    @ObservationIgnored private var endInput: (() -> Void)?
    @ObservationIgnored private var token = UUID()

    var localNano: Bool { macRoute == "nano" }

    func startNano(receive: @escaping @MainActor (String) -> Void) {
        startCapture(route: "nano", name: "Nano", send: { [weak self] id, _ in
            self?.decodeNano(id)
        }, receive: receive)
    }

    func retryNano() { if localNano { decodeNano(token) } }

    private func decodeNano(_ id: UUID) {
        guard let bytes = takeAudio(id: id) else { return }
        issue = nil
        job = Task {
            do {
                let text = try await PhoneNano.shared.transcript(bytes, authorized: { [weak self] in
                    self?.token == id && self?.localNano == true && self?.state == .finishing
                })
                guard !Task.isCancelled, token == id else { return }
                resolve(id, text: text)
            } catch {
                if token == id { issue = "Nano unavailable. Recording held until you retry or leave the app." }
            }
        }
    }

    func startCapture(route: String, name: String,
                    send: @escaping @MainActor (UUID, Int) -> Void,
                    receive: @escaping @MainActor (String) -> Void) {
        guard !active else { return }
        state = .preparing
        issue = nil
        macRoute = route
        macName = name
        completion = receive
        let owner = UUID()
        token = owner
        job = Task { [weak self] in
            guard let self else { return }
            let allowed = await AVAudioApplication.requestRecordPermission()
            guard token == owner, !Task.isCancelled else { return }
            guard allowed else {
                reset()
                issue = "Allow Microphone in iPhone Settings → Apps → 0xTensor."
                return
            }
            if route == "nano" {
                Task { [weak self] in
                    await PhoneNano.shared.warm(authorized: { [weak self] in
                        self?.token == owner && self?.localNano == true && self?.active == true
                    })
                }
            }
            let audio = AVAudioSession.sharedInstance()
            do {
                try audio.setCategory(.record, mode: .measurement)
                try audio.setActive(true)
                let engine = AVAudioEngine()
                let node = engine.inputNode
                let format = node.outputFormat(forBus: 0)
                let pcm = try SpeechPCM(format)
                let meter = VoiceLevel()
                self.meter = meter
                node.installTap(onBus: 0, bufferSize: 2048, format: format) { @Sendable chunk, _ in
                    meter.measure(chunk)
                    pcm.append(chunk)
                }
                endInput = {
                    node.removeTap(onBus: 0)
                    engine.stop()
                    try? audio.setActive(false, options: .notifyOthersOnDeactivation)
                }
                transfer = { [weak self] id in
                    guard let self else { return }
                    let data = try pcm.finish()
                    pendingAudio = data
                    send(id, data.count)
                }
                try engine.start()
                state = .recording
                duration = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(119)) } catch { return }
                    if self?.token == owner { self?.finish() }
                }
            } catch {
                reset()
                try? audio.setActive(false, options: .notifyOthersOnDeactivation)
                issue = "Check the microphone and audio route."
            }
        }
    }

    func takeAudio(id: UUID) -> Data? {
        guard id == token, state == .finishing, macRoute != nil else { return nil }
        return pendingAudio
    }

    func resolve(_ id: UUID, text: String? = nil, error: String? = nil) {
        guard id == token, state == .finishing, macRoute != nil else { return }
        if let error, pendingAudio != nil { issue = error; return }
        if let text, !text.isEmpty { completion?(text) }
        reset()
        issue = error
    }

    func start(receive: @escaping @MainActor (String) -> Void) {
        guard !active else { return }
        guard #available(iOS 26, *) else {
            issue = "On-device SpeechTranscriber requires iOS 26 or later."
            return
        }
        state = .preparing
        issue = nil
        let owner = UUID()
        token = owner
        job = Task { [weak self] in
            guard let self else { return }
            defer { if owner == token { reset() } }
            do {
                let allowed = await AVAudioApplication.requestRecordPermission()
                try Task.checkCancellation()
                guard allowed else {
                    issue = "Allow Microphone in iPhone Settings → Apps → 0xTensor."
                    return
                }
                let module = try await AppleTranscription.prepare(.current)
                guard let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module])
                else { throw SpeechFeed.Failure.badFormat }
                try Task.checkCancellation()
                let audio = AVAudioSession.sharedInstance()
                try audio.setCategory(.record, mode: .measurement)
                try audio.setActive(true)
                var capturing = false
                defer { if !capturing && token == owner { try? audio.setActive(false, options: .notifyOthersOnDeactivation) } }
                let engine = AVAudioEngine()
                let node = engine.inputNode
                let format = node.outputFormat(forBus: 0)
                let feed = try SpeechFeed(from: format, to: target)
                let meter = VoiceLevel()
                self.meter = meter
                node.installTap(onBus: 0, bufferSize: 2048, format: format) { @Sendable buffer, _ in
                    meter.measure(buffer)
                    feed.append(buffer)
                }
                endInput = {
                    node.removeTap(onBus: 0)
                    engine.stop()
                    feed.finish()
                    try? audio.setActive(false, options: .notifyOthersOnDeactivation)
                }
                capturing = true
                try engine.start()
                state = .recording
                duration = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(120)) } catch { return }
                    self?.finish()
                }
                let text = try await AppleTranscription.recognize(module, feed: feed) { [weak self] text in
                    if self?.token == owner { self?.preview = text }
                }
                try Task.checkCancellation()
                guard owner == token else { return }
                guard state == .finishing, !text.isEmpty else {
                    issue = "Couldn’t finish dictation. Try again."
                    return
                }
                receive(text)
            } catch {
                if !Task.isCancelled && token == owner {
                    issue = "On-device transcription isn’t available. Check the iPhone language, microphone and speech download."
                }
            }
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    /// No audio session or permission requests for interface checks.
    func fixture(_ text: String, state: State) {
        self.state = state
        preview = text
    }

    func fixtureUpload(route: String, data: Data, receive: @escaping @MainActor (String) -> Void) -> UUID {
        token = UUID()
        state = .finishing
        macRoute = route
        macName = "Cohere Transcribe 2 Nano"
        completion = receive
        pendingAudio = data
        return token
    }

    func fixtureAmplitude(_ amplitude: Float) {
        if let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1),
           let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512) {
            buffer.frameLength = 512
            for i in 0..<512 { buffer.floatChannelData?[0][i] = amplitude * sin(Float(i)) }
            meter.measure(buffer)
        }
    }
    #endif

    func finish() {
        guard state == .recording else { return }
        state = .finishing
        duration?.cancel()
        endInput?()
        endInput = nil
        if let transfer {
            self.transfer = nil
            do { try transfer(token) }
            catch {
                reset()
                issue = "Record at least a quarter second and finish within two minutes."
            }
        }
    }

    func cancel() {
        token = UUID()
        job?.cancel()
        reset()
        issue = nil
    }

    private func reset() {
        duration?.cancel()
        endInput?()
        endInput = nil
        job = nil
        transfer = nil
        pendingAudio = nil
        savePreview = nil
        completion = nil
        macName = nil
        macRoute = nil
        preview = ""
        state = .idle
    }
}
