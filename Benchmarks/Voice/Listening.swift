import AVFAudio
import SwiftUI

@MainActor @Observable final class Listening {
    let order: [VoiceResult]
    private(set) var scores: [String: Int] = [:]
    private(set) var heard: Set<String> = []
    private(set) var playing: String?
    var revealed = false
    var problem: String?
    private var player: AVAudioPlayer?
    private var monitor: Task<Void, Never>?

    init(voices: [VoiceResult]) { order = voices.shuffled() }

    func rate(_ voice: String, _ value: Int) {
        guard heard.contains(voice), !revealed else { return }
        scores[voice] = value
    }

    func play(_ voice: VoiceResult, index: Int, folder: URL) {
        let repeatTap = playing == voice.name
        stop()
        if repeatTap { return }
        do {
            problem = nil
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.ambient, mode: .default)
            try audio.setActive(true)
            let player = try AVAudioPlayer(contentsOf: folder.appending(path: voice.files[index]))
            guard player.play() else {
                try? audio.setActive(false)
                problem = "Couldn’t start playback."
                return
            }
            self.player = player
            playing = voice.name
            monitor = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
                if player.currentTime > 0.2 { self?.heard.insert(voice.name) }
                while player.isPlaying {
                    do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                }
                self?.stop()
            }
        } catch {
            stop()
            problem = "Couldn’t play this sample. Check the audio route."
        }
    }

    func stop() {
        monitor?.cancel()
        monitor = nil
        player?.stop()
        player = nil
        if playing != nil { try? AVAudioSession.sharedInstance().setActive(false) }
        playing = nil
    }
}

struct ListeningView: View {
    let lab: Listening
    let folder: URL
    @State private var line = 0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Script", selection: $line) {
                        ForEach(0..<(lab.order.first?.files.count ?? 0), id: \.self) {
                            Text("Line \($0 + 1)").tag($0)
                        }
                    }.pickerStyle(.segmented).onChange(of: line) { lab.stop() }
                    Text("Compare the same line on each voice. Rate naturalness from 1 to 5. Headphones help with pauses and consonants.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if let problem = lab.problem { Text(problem).foregroundStyle(.red) }
                ForEach(Array(lab.order.enumerated()), id: \.element.id) { i, voice in
                    Section {
                        HStack {
                            let title = lab.revealed ? voice.name : "Voice \(i + 1)"
                            Button { lab.play(voice, index: line, folder: folder) } label: {
                                Image(systemName: lab.playing == voice.name ? "stop.circle.fill" : "play.circle.fill")
                                    .font(.title).frame(width: 44, height: 44)
                            }.buttonStyle(.borderless).accessibilityLabel(lab.playing == voice.name ? "Stop" : "Play " + title)
                            Text(title).font(.headline)
                            Spacer()
                            if let value = lab.scores[voice.name] { Text("\(value)/5").monospacedDigit() }
                        }
                        if lab.revealed {
                            Text(String(format: "%.0f ms render · %.2f× duration", voice.render, voice.rtf))
                                .font(.caption.monospacedDigit())
                        } else {
                            HStack(spacing: 0) {
                                ForEach(1...5, id: \.self) { value in
                                    Button { lab.rate(voice.name, value) } label: {
                                        Image(systemName: value <= (lab.scores[voice.name] ?? 0) ? "star.fill" : "star")
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                    }.buttonStyle(.borderless).accessibilityLabel("\(value) stars")
                                }
                            }.disabled(!lab.heard.contains(voice.name))
                        }
                    }
                }
                Section {
                    if !lab.revealed {
                        Button("Reveal voices and include ratings") { lab.revealed = true }
                            .disabled(lab.scores.count != lab.order.count)
                    } else {
                        Text("Open Tune to see how your ratings affect the ranking.")
                    }
                } footer: {
                    Text("Blind order is shuffled. The optimizer uses only your ratings and measured costs. Samples were rendered on the Mac, normalized to 16 kHz mono and stored locally. Silent mode may mute playback.")
                }
            }
            .navigationTitle("Blind listening")
            .onDisappear { lab.stop() }
        }
    }
}

struct OverlapStudy: View {
    let apply: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var trial = Session(lines: ["Mm-hmm.", "Yeah.", "Right.", "Wait.", "No, I meant Friday.", "Let me finish."])
    private var result: OverlapProfile? { OverlapProfile(trial.takes.map(\.samples)) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Say each phrase as you would while someone is talking. Leave a little quiet on each side.")
                    Text("This measures speech duration in isolation. It cannot measure live echo or intent.").font(.footnote)
                }
                ForEach(trial.takes) { take in
                    Button {
                        if trial.recording { trial.stop() }
                        else { trial.index = take.id; trial.start() }
                    } label: {
                        HStack {
                            Text(take.reference)
                            Spacer()
                            if trial.index == take.id && trial.busy {
                                Text(trial.preparing ? "Preparing…" : "Stop")
                            } else {
                                Image(systemName: take.ready ? "checkmark.circle.fill" : "mic")
                            }
                        }.frame(minHeight: 38)
                    }.disabled(trial.preparing || (trial.recording && take.id != trial.index))
                }
                if let issue = trial.problem { Text(issue).foregroundStyle(.red) }
                if let result {
                    Section("Median speech span") {
                        LabeledContent("Acknowledgments", value: "\(result.acknowledgment) ms")
                        LabeledContent("Interruptions", value: "\(result.response) ms")
                        if let minimum = result.minimum {
                            Button("Test a \(minimum) ms minimum") { apply(minimum); dismiss() }
                                .disabled(trial.busy)
                        } else {
                            Text("Duration alone isn’t selective enough for the tested range. Keep your current settings.")
                        }
                    }
                } else if trial.ready.count == 6 {
                    Text("Some speech was too quiet. Try recording the short phrases again.")
                }
            }
            .navigationTitle("Interruptions")
            .toolbar { Button("Done") { dismiss() } }
            .onChange(of: phase) {
                if phase == .background { trial.clear() }
                if phase == .inactive && trial.recording { trial.cancel() }
            }
            .onDisappear { trial.clear() }
        }
    }
}
