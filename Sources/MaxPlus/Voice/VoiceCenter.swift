import AVFoundation
import Foundation
import Observation
import Speech

/// Local-only voice. Instantiation never asks for permission or starts an audio device.
@MainActor @Observable final class VoiceCenter: NSObject {
    var provider: String { didSet { defaults.set(provider, forKey: "voice.provider") } }
    var voiceID: String { didSet { defaults.set(voiceID, forKey: "voice.id") } }
    var speed: Double { didSet { defaults.set(speed, forKey: "voice.speed") } }
    var endpoint: String { didSet { defaults.set(endpoint, forKey: "voice.endpoint") } }
    var model: String { didSet { defaults.set(model, forKey: "voice.model") } }
    var localVoice: String { didSet { defaults.set(localVoice, forKey: "voice.localVoice") } }
    let transcription: TranscriptionService
    @ObservationIgnored private var finishInput: (() -> Void)?
    private(set) var listening = false
    private(set) var speaking = false
    private(set) var preparing = false
    var issue: String?
    private(set) var transcript = ""
    @ObservationIgnored private(set) var systemPressure: DispatchSource.MemoryPressureEvent = .normal
    @ObservationIgnored private var recordingKind: TranscriptionPlan.Kind?
    var active: Bool { listening || speaking || preparing }
    var voices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().sorted { ($0.language, $0.name) < ($1.language, $1.name) }
    }
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let synth = AVSpeechSynthesizer()
    @ObservationIgnored private var inputLevel: VoiceLevel?
    @ObservationIgnored private var speechID: ObjectIdentifier?
    @ObservationIgnored private var lastWord: TimeInterval?

    /// System speech exposes word boundaries, not samples. Keep that fallback event-driven.
    func level() -> Double {
        if listening { return inputLevel?.value ?? 0 }
        guard speaking else { return 0 }
        if let player {
            player.updateMeters()
            return VoiceLevel.scaled(decibels: player.averagePower(forChannel: 0))
        }
        guard let lastWord else { return 0 }
        return max(0, 1 - (ProcessInfo.processInfo.systemUptime - lastWord) / 0.28)
    }

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var deadline: Task<Void, Never>?
    @ObservationIgnored private var capture: AVAudioEngine?
    @ObservationIgnored private var recognition: SFSpeechRecognitionTask?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var pressureSource: DispatchSourceMemoryPressure?

    override convenience init() { self.init(defaults: .standard) }
    init(defaults: UserDefaults) {
        self.defaults = defaults
        transcription = TranscriptionService(defaults)
        provider = defaults.string(forKey: "voice.provider") ?? "system"
        voiceID = defaults.string(forKey: "voice.id") ?? ""
        speed = defaults.object(forKey: "voice.speed") as? Double ?? 1
        endpoint = defaults.string(forKey: "voice.endpoint") ?? "http://127.0.0.1:8880/v1/audio/speech"
        model = defaults.string(forKey: "voice.model") ?? "kokoro"
        localVoice = defaults.string(forKey: "voice.localVoice") ?? "af_heart"
        super.init()
        synth.delegate = self
        let pressure = DispatchSource.makeMemoryPressureSource(
            eventMask: [.normal, .warning, .critical], queue: .main)
        pressureSource = pressure
        pressure.setEventHandler { [weak self] in
            // Dispatch data is valid during the source callback. This source runs on main.
            MainActor.assumeIsolated {
                guard let self, let flags = self.pressureSource?.data else { return }
                self.updatePressure(flags)
            }
        }
        pressure.resume()
    }

    func dictationLimit(pressure: String?, thermal: String?) -> String? {
        VoicePolicy.limit(for: transcription.kind, system: systemPressure, pressure: pressure, thermal: thermal)
    }

    func updatePressure(_ flags: DispatchSource.MemoryPressureEvent) {
        systemPressure = flags
        guard flags.contains(.warning) || flags.contains(.critical) else { return }
        // The only helper that can be preparing without a recording is Nano.
        let kind = transcription.runningKind ?? .nano
        if VoicePolicy.limit(for: kind, system: flags, pressure: nil, thermal: nil) != nil {
            transcription.cancel()
        }
        guard listening || preparing || (speaking && provider != "system"),
              let reason = VoicePolicy.limit(for: recordingKind, system: flags, pressure: nil, thermal: nil)
        else { return }
        let isDictation = recordingKind != nil
        stop()
        issue = isDictation ? reason : "Local voice paused under memory pressure. System voices are available."
    }

    func stop() {
        generation = UUID()
        recordingKind = nil
        finishInput = nil
        work?.cancel()
        work = nil
        deadline?.cancel()
        deadline = nil
        speechID = nil
        lastWord = nil
        inputLevel = nil
        synth.stopSpeaking(at: .immediate)
        player?.stop()
        player = nil
        if let capture {
            capture.stop()
            capture.inputNode.removeTap(onBus: 0)
        }
        capture = nil
        request?.endAudio()
        request = nil
        recognition?.cancel()
        recognition = nil
        listening = false
        speaking = false
        preparing = false
        transcript = ""
    }

    func speak(_ text: String, pressure: String? = nil, thermal: String? = nil) {
        stop()
        issue = nil
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard text.utf8.count <= 32_000 else {
            issue = "Choose a shorter answer to read aloud (up to 32 KB)."
            return
        }
        if provider == "system" {
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice =
                AVSpeechSynthesisVoice(identifier: voiceID)
                ?? AVSpeechSynthesisVoice(language: Locale.current.language.languageCode?.identifier)
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(min(1.5, max(0.5, speed)))
            speaking = true
            speechID = ObjectIdentifier(utterance)
            synth.speak(utterance)
            return
        }
        guard VoicePolicy.permitsLocalModel(pressure: pressure, thermal: thermal, system: systemPressure)
        else {
            issue =
                "Local voice paused for memory or heat. Choose a system voice or wait for your Mac to recover."
            return
        }
        let token = generation
        preparing = true
        work = Task { [weak self] in
            guard let self else { return }
            do {
                let url = try VoicePolicy.endpoint(endpoint)
                guard !model.trimmingCharacters(in: .whitespaces).isEmpty,
                    !localVoice.trimmingCharacters(in: .whitespaces).isEmpty
                else {
                    throw VoiceFailure("Enter a model and voice supported by your local server.")
                }
                let audio = try await LocalSpeechClient.audio(
                    url: url, text: text, model: model, voice: localVoice, speed: speed)
                try Task.checkCancellation()
                guard token == generation else { return }
                let next = try AVAudioPlayer(data: audio)
                next.isMeteringEnabled = true
                next.delegate = self
                guard next.prepareToPlay(), next.play() else {
                    throw VoiceFailure("The local server returned audio that could not be played.")
                }
                player = next
                preparing = false
                speaking = true
            } catch {
                guard token == generation else { return }
                preparing = false
                speaking = false
                if !(error is CancellationError) {
                    issue =
                        (error as? VoiceFailure)?.message
                        ?? "Local voice could not connect or return playable audio. Check the server and model."
                }
            }
        }
    }

    // MARK: Dictation

    func dictate(
        pressure: String? = nil, thermal: String? = nil, receive: @escaping @MainActor (String) -> Void
    ) {
        stop()
        issue = nil
        if let limit = dictationLimit(pressure: pressure, thermal: thermal) {
            issue = limit
            return
        }
        recordingKind = transcription.kind
        if transcription.kind == .apple {
            recognizeWhileSpeaking(receive)
        } else {
            recordForTranscription(receive)
        }
    }

    func finishDictation() {
        if let finishInput { finishInput() }
        else { stop() }
    }

    /// Apple's recognizer returns words while the person is still talking.
    private func recognizeWhileSpeaking(_ receive: @escaping @MainActor (String) -> Void) {
        // Preflight before authorization: unsupported locales must never fall back to a server.
        guard let recognizer = SFSpeechRecognizer(locale: .current),
            recognizer.supportsOnDeviceRecognition
        else {
            issue =
                "On-device dictation is unavailable for this language. Enable and install your language in macOS Dictation settings."
            return
        }
        guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil,
            Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil
        else {
            issue =
                "Dictation requires the installed Max Plus app with microphone and speech privacy descriptions."
            return
        }
        let owner = generation
        preparing = true
        work = Task { [weak self] in
            let denied = await Self.missingPermission()
            guard let self, owner == generation, !Task.isCancelled else { return }
            if let denied {
                preparing = false
                issue = "Allow \(denied) for Max Plus in System Settings → Privacy & Security."
                return
            }
            do {
                try startRecognition(with: recognizer, receive)
                preparing = false
                listening = true
                deadline = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                    if self?.generation == owner { self?.stop() }
                }
            } catch {
                stop()
                issue =
                    (error as? VoiceFailure)?.message
                    ?? "Could not start the microphone. Check your audio input in System Settings."
            }
        }
    }

    /// Asks for each permission in turn. Returns the name of the first one refused.
    private static func missingPermission() async -> String? {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { @Sendable in
                continuation.resume(returning: $0 == .authorized)
            }
        }
        guard speech else { return "Speech Recognition" }
        guard !Task.isCancelled else { return nil } // Stopped meanwhile. Don't ask for more.
        return await AVCaptureDevice.requestAccess(for: .audio) ? nil : "Microphone"
    }

    /// Both callbacks run on Apple's threads. Without `@Sendable` Swift would assume the
    /// main actor and stop the app on the first one.
    private func startRecognition(
        with recognizer: SFSpeechRecognizer, _ receive: @escaping @MainActor (String) -> Void
    ) throws {
        guard recognizer.isAvailable else {
            throw VoiceFailure("On-device speech recognition is currently unavailable.")
        }
        let audio = AVAudioEngine()
        let input = audio.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw VoiceFailure("No working microphone was found.")
        }
        // Apple supports appending from the audio thread.
        nonisolated(unsafe) let speech = SFSpeechAudioBufferRecognitionRequest()
        speech.requiresOnDeviceRecognition = true
        speech.shouldReportPartialResults = true
        let meter = VoiceLevel()
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable buffer, _ in
            meter.measure(buffer)
            speech.append(buffer)
        }
        inputLevel = meter
        capture = audio
        request = speech
        let owner = generation
        recognition = recognizer.recognitionTask(with: speech) { @Sendable [weak self] result, error in
            let words = result?.bestTranscription.formattedString
            let final = result?.isFinal == true
            let failed = error != nil
            Task { @MainActor [weak self] in
                guard let self, owner == generation else { return }
                if let words {
                    transcript = words
                    receive(words)
                }
                if final || failed { stop() }
                if failed && !final {
                    issue = "Dictation ended. Check your microphone and on-device language availability."
                }
            }
        }
        audio.prepare()
        try audio.start()
    }

    /// Nano and the local API take the whole recording once the person has finished.
    private func recordForTranscription(_ receive: @escaping @MainActor (String) -> Void) {
        let owner = generation
        let plan = transcription.plan
        guard plan.backend != nil, !transcription.running else {
            issue = "Check the transcription provider in Settings → Voice or finish the current request."
            return
        }
        preparing = true
        work = Task { [weak self] in
            guard let self else { return }
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                if owner == generation { stop(); issue = "Allow Microphone in System Settings → Privacy & Security." }
                return
            }
            guard owner == generation, !Task.isCancelled else { return }
            do {
                let audio = AVAudioEngine()
                let input = audio.inputNode
                let format = input.outputFormat(forBus: 0)
                let buffer = try SpeechPCM(format)
                let meter = VoiceLevel()
                input.installTap(onBus: 0, bufferSize: 2048, format: format) { @Sendable samples, _ in
                    meter.measure(samples)
                    buffer.append(samples)
                }
                capture = audio
                inputLevel = meter
                try audio.start()
                preparing = false
                listening = true
                finishInput = { [weak self] in
                    guard let self, owner == generation else { return }
                    finishInput = nil
                    deadline?.cancel()
                    input.removeTap(onBus: 0)
                    audio.stop()
                    capture = nil
                    listening = false
                    preparing = true
                    work = Task {
                        defer { if owner == generation { stop() } }
                        do {
                            let text = try await transcription.transcribe(buffer.finish(), using: plan)
                            if owner == generation && !Task.isCancelled { receive(text) }
                        } catch {
                            if owner == generation {
                                issue = (error as? VoiceFailure)?.message ?? "Check the audio input or local transcription service."
                            }
                        }
                    }
                }
                deadline = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                    if self?.generation == owner { self?.finishDictation() }
                }
            } catch {
                stop()
                issue = "Couldn’t open the microphone. Check your audio input."
            }
        }
    }
}

extension VoiceCenter: AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange,
        utterance: AVSpeechUtterance
    ) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, speaking, speechID == id else { return }
            lastWord = ProcessInfo.processInfo.systemUptime
        }
    }
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
    ) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, speechID == id else { return }
            speaking = false
            speechID = nil
            lastWord = nil
        }
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.player?.isPlaying == false else { return }
            speaking = false
            self.player = nil
        }
    }
}
