import AVFoundation

@MainActor protocol VoiceOutput: AnyObject {
    var queued: Int { get }
    func play(_ data: Data) throws
}

/// The microphone and speaker of one call. Calls never know which room they are in.
@MainActor protocol CallAudio: VoiceOutput {
    var playedMS: Int { get }
    var transition: (@MainActor (LiveCallFailure.Stage) -> Void)? { get set }
    func start(input: @escaping @MainActor @Sendable (Result<Data, LiveCallFailure>) -> Void) throws
    func beginReply()
    func duck(_ enabled: Bool)
    func hold(_ enabled: Bool)
    func cut()
    func close()
}

/// Capture and playback share a voice-processing graph so the speaker signal is
/// available to echo cancellation on both platforms.
@MainActor final class DuplexAudio: CallAudio {
    // On iPhone the session must be active before the graph snapshots its route.
    private lazy var engine = AVAudioEngine()
    #if os(iOS)
    private var canRestartAtStartup = true
    #endif
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
    private var tapped = false
    private var epoch = UUID()
    private(set) var queued = 0
    private var held = false
    private var fade: Task<Void, Never>?
    private var played = 0
    /// Audio of the current reply that has reached the speaker.
    var playedMS: Int { played / 24 }
    private var observers: [NSObjectProtocol] = []
    private var closed = false
    var transition: (@MainActor (LiveCallFailure.Stage) -> Void)?

    private func during(_ stage: LiveCallFailure.Stage, _ action: () throws -> Void) throws {
        do { try action(); transition?(stage) }
        catch { throw LiveCallFailure.capture(error, at: stage) }
    }

    // Voice processing can expose a multichannel aggregate input and a mixer
    // at a different rate. Keep the processed mic mono and match both clients.
    static func formats(input: AVAudioFormat, output: AVAudioFormat) throws
        -> (microphone: AVAudioFormat, speakers: AVAudioFormat) {
        let rate = input.sampleRate
        guard rate.isFinite, rate > 0, input.channelCount > 0,
              output.sampleRate > 0, output.channelCount > 0,
              let microphone = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let speakers = AVAudioFormat(standardFormatWithSampleRate: rate, channels: output.channelCount)
        else { throw LiveCallFailure(stage: .formatConversion, category: .unavailable) }
        return (microphone, speakers)
    }

    func start(input: @escaping @MainActor @Sendable (Result<Data, LiveCallFailure>) -> Void) throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try during(.audioSession) {
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true)
        }
        #endif
        let source = engine.inputNode
        try during(.voiceProcessing) { try source.setVoiceProcessingEnabled(true) }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        let output = engine.outputNode.inputFormat(forBus: 0)
        let io = try Self.formats(input: source.outputFormat(forBus: 0), output: output)
        if output.sampleRate != io.speakers.sampleRate {
            engine.connect(engine.mainMixerNode, to: engine.outputNode, format: io.speakers)
        }
        let converter: SpeechPCM
        do { converter = try SpeechPCM(io.microphone); transition?(.formatConversion) }
        catch { throw LiveCallFailure(stage: .formatConversion, category: .conversion) }
        let receive: @MainActor @Sendable (Result<Data, LiveCallFailure>) -> Void = { [weak self] result in
            guard let self, !closed else { return }
            #if os(iOS)
            canRestartAtStartup = false
            #endif
            input(result)
        }
        source.installTap(onBus: 0, bufferSize: 512, format: io.microphone) { @Sendable buffer, _ in
            converter.append(buffer)
            let data = converter.drain()
            let result: Result<Data, LiveCallFailure> = data.map { .success($0) }
                ?? .failure(.init(stage: .formatConversion, category: .conversion))
            Task { @MainActor in receive(result) }
        }
        tapped = true
        engine.prepare()
        try during(.engineStart) { try engine.start() }
        player.play()
        observe(.AVAudioEngineConfigurationChange, object: engine, input: input)
        #if os(iOS)
        observe(AVAudioSession.interruptionNotification, object: session, input: input)
        #endif
    }

    private func observe(_ name: Notification.Name, object: AnyObject,
                         input: @escaping @MainActor @Sendable (Result<Data, LiveCallFailure>) -> Void) {
        let route = currentRoute()
        let mic = engine.inputNode.outputFormat(forBus: 0)
        let output = engine.outputNode.inputFormat(forBus: 0)
        observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) { [weak self] note in
            #if os(iOS)
            if name == AVAudioSession.interruptionNotification,
               (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.ended.rawValue {
                return
            }
            #endif
            Task { @MainActor [weak self] in
                guard let self, !closed else { return }
                // Session activation can enqueue a configuration change. Never restart
                // after capture begins, across a device change, or on an interruption.
                guard name == .AVAudioEngineConfigurationChange,
                      !route.isEmpty, currentRoute() == route,
                      engine.inputNode.outputFormat(forBus: 0) == mic,
                      engine.outputNode.inputFormat(forBus: 0) == output else {
                    input(.failure(.init(stage: .input, category: .routeChanged)))
                    return
                }
                if engine.isRunning { return }
                #if os(iOS)
                if canRestartAtStartup {
                    canRestartAtStartup = false
                    do {
                        try engine.start()
                        if !player.isPlaying { player.play() }
                        return
                    } catch {
                        input(.failure(.init(stage: .engineStart, category: .unavailable)))
                        return
                    }
                }
                #endif
                input(.failure(.init(stage: .input, category: .routeChanged)))
            }
        })
    }

    private func currentRoute() -> [String] {
        #if os(iOS)
        let route = AVAudioSession.sharedInstance().currentRoute
        guard !route.inputs.isEmpty, !route.outputs.isEmpty else { return [] }
        return (route.inputs + route.outputs).map(\.uid)
        #else
        let devices = [engine.inputNode.auAudioUnit.deviceID, engine.outputNode.auAudioUnit.deviceID]
        return devices.contains(0) ? [] : devices.map { String($0) }
        #endif
    }

    func duck(_ enabled: Bool) { if !held { player.volume = enabled ? 0.5 : 1 } }

    /// Pause mid-word without losing the queue. Later audio waits behind it.
    func hold(_ enabled: Bool) {
        guard held != enabled else { return }
        held = enabled
        fade?.cancel()
        // Ease out and back in. A hard stop in the middle of a word sounds broken.
        if enabled {
            fade = Task {
                for step in [0.6, 0.3, 0.1, 0] {
                    player.volume = Float(step)
                    do { try await Task.sleep(for: .milliseconds(15)) } catch { return }
                }
                if held { player.pause() } // The hold may have ended while this waited its turn.
            }
        } else if engine.isRunning {
            player.volume = 0.3
            player.play()
            fade = Task {
                do { try await Task.sleep(for: .milliseconds(30)) } catch { return }
                if !held { player.volume = 1 }
            }
        }
    }

    func beginReply() { played = 0 }

    func play(_ data: Data) throws {
        guard !closed, engine.isRunning, data.count > 0, data.count <= 1152000, data.count.isMultiple(of: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(data.count/2)),
              let samples = buffer.floatChannelData?[0] else { throw LiveCallFailure(stage: .playbackQueued, category: .unavailable) }
        buffer.frameLength = buffer.frameCapacity
        data.withUnsafeBytes { raw in
            for (i, x) in raw.bindMemory(to: Int16.self).enumerated() { samples[i] = Float(x) / 32768 }
        }
        queued += 1
        let owner = epoch, frames = Int(buffer.frameLength)
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, epoch == owner else { return }
                queued -= 1
                played += frames
                // Engine callback evidence; audibility still requires a physical check.
                transition?(.playbackCompleted)
            }
        }
        transition?(.playbackQueued)
        if !held, !player.isPlaying { player.play() }
    }

    func cut() {
        epoch = UUID()
        queued = 0
        held = false
        fade?.cancel()
        player.stop()
        duck(false)
    }

    func close() {
        guard !closed else { return }
        closed = true
        transition = nil
        for token in observers { NotificationCenter.default.removeObserver(token) }
        observers.removeAll()
        if tapped { engine.inputNode.removeTap(onBus: 0); tapped = false }
        cut()
        engine.stop()
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}
