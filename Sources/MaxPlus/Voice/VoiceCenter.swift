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
    private(set) var listening = false
    private(set) var speaking = false
    private(set) var preparing = false
    var issue: String?
    private(set) var transcript = ""
    private(set) var memoryConstrained = false
    var active: Bool { listening || speaking || preparing }
    var voices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().sorted { ($0.language, $0.name) < ($1.language, $1.name) }
    }
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let synth = AVSpeechSynthesizer()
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
            Task { @MainActor [weak self] in
                guard let self, let flags = pressureSource?.data else { return }
                memoryConstrained = flags.contains(.warning) || flags.contains(.critical)
                if memoryConstrained && (listening || preparing || (speaking && provider != "system")) {
                    stop()
                    issue =
                        "Voice stopped to ease unified-memory pressure. System read aloud remains available."
                }
            }
        }
        pressure.resume()
    }

    func stop() {
        generation = UUID()
        work?.cancel()
        work = nil
        deadline?.cancel()
        deadline = nil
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
            synth.speak(utterance)
            return
        }
        guard !memoryConstrained, VoicePolicy.permitsLocalModel(pressure: pressure, thermal: thermal)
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

    func dictate(
        pressure: String? = nil, thermal: String? = nil, receive: @escaping @MainActor (String) -> Void
    ) {
        stop()
        issue = nil
        guard !memoryConstrained, VoicePolicy.permitsLocalModel(pressure: pressure, thermal: thermal)
        else {
            issue = "Dictation paused while your Mac is under memory or thermal pressure."
            return
        }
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
        let token = generation
        preparing = true
        work = Task { [weak self] in
            guard let self else { return }
            let authorized = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization {
                    continuation.resume(returning: $0 == .authorized)
                }
            }
            guard token == generation, !Task.isCancelled else { return }
            guard authorized else {
                preparing = false
                issue = "Allow Speech Recognition for Max Plus in System Settings → Privacy & Security."
                return
            }
            let microphone = await AVCaptureDevice.requestAccess(for: .audio)
            guard token == generation, !Task.isCancelled else { return }
            guard microphone else {
                preparing = false
                issue = "Allow Microphone for Max Plus in System Settings → Privacy & Security."
                return
            }
            do {
                guard recognizer.isAvailable else {
                    throw VoiceFailure("On-device speech recognition is currently unavailable.")
                }
                let audio = AVAudioEngine()
                let input = audio.inputNode
                let format = input.outputFormat(forBus: 0)
                guard format.sampleRate > 0, format.channelCount > 0 else {
                    throw VoiceFailure("No working microphone was found.")
                }
                let speech = SFSpeechAudioBufferRecognitionRequest()
                speech.requiresOnDeviceRecognition = true
                speech.shouldReportPartialResults = true
                input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                    speech.append(buffer)
                }
                capture = audio
                request = speech
                recognition = recognizer.recognitionTask(with: speech) { [weak self] result, error in
                    let words = result?.bestTranscription.formattedString
                    let final = result?.isFinal == true
                    let failed = error != nil
                    Task { @MainActor [weak self] in
                        guard let self, token == self.generation else { return }
                        if let words {
                            self.transcript = words
                            receive(words)
                        }
                        if final || failed {
                            self.stop()
                            if failed && !final {
                                self.issue =
                                    "Dictation ended. Check your microphone and on-device language availability."
                            }
                        }
                    }
                }
                audio.prepare()
                try audio.start()
                preparing = false
                listening = true
                deadline = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(60))
                    guard !Task.isCancelled, let self, token == generation else { return }
                    stop()
                }
            } catch {
                stop()
                issue =
                    (error as? VoiceFailure)?.message
                    ?? "Could not start the microphone. Check your audio input in System Settings."
            }
        }
    }
}

extension VoiceCenter: AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
    ) {
        Task { @MainActor [weak self] in if self?.synth.isSpeaking == false { self?.speaking = false } }
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.player?.isPlaying == false else { return }
            speaking = false
            self.player = nil
        }
    }
}
