import SwiftUI

struct LabWorkspace: View {
    @State private var session = Session()
    @State private var replay: Replay?
    @State private var listening: Listening?
    @State private var failed = false
    @State private var page = 0
    @Environment(\.scenePhase) private var phase
    private let folder = Bundle.main.bundleURL.appending(path: "Replay")

    var body: some View {
        TabView(selection: $page) {
            Tab("Tune", systemImage: "slider.horizontal.3", value: 0) {
                if let replay, let listening {
                    TuneView(bank: replay, session: session, listening: listening)
                } else if failed {
                    ContentUnavailableView("Replay unavailable", systemImage: "exclamationmark.triangle",
                                           description: Text("Rebuild Voice Lab with the validated benchmark pack. Recordings still work."))
                } else { ProgressView("Opening replay…") }
            }
            Tab("Voices", systemImage: "waveform", value: 1) {
                if let listening {
                    ListeningView(lab: listening, folder: folder)
                } else if failed {
                    ContentUnavailableView("Listening samples unavailable", systemImage: "waveform")
                } else { ProgressView("Opening samples…") }
            }
            Tab("Record", systemImage: "mic", value: 2) { Studio(session: session) }
        }
        .tint(.indigo)
        .overlay { if phase != .active { Color(uiColor: .systemBackground).ignoresSafeArea() } }
        .task {
            guard replay == nil else { return }
            do {
                let data = try Replay.load(folder)
                replay = data
                listening = Listening(voices: data.voices)
                #if DEBUG && targetEnvironment(simulator)
                try? await Task.sleep(for: .seconds(1))
                if CommandLine.arguments.contains("--voices") { page = 1 }
                if CommandLine.arguments.contains("--record") { page = 2 }
                #endif
            } catch { failed = true }
        }
        .onChange(of: page) {
            listening?.stop()
            if session.busy { session.cancel() }
        }
        .onChange(of: phase) {
            if phase != .active { listening?.stop() }
            if phase == .background { session.clear() }
        }
    }
}

private struct TuneView: View {
    let bank: Replay
    let session: Session
    let listening: Listening
    @State private var settings = Priorities()
    @State private var result: Recommendation?
    @State private var copied = false
    @State private var profile: Cadence?
    @State private var calibrationIssue = false
    @State private var matching = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 9) {
                        Label("MAC REPLAY  /  \(bank.stamp)", systemImage: "cpu")
                            .font(.caption.monospaced().bold()).foregroundStyle(.indigo)
                        Text("Conversation tuning").font(.title2.weight(.semibold)).tracking(-0.5)
                        Text("Re-rank measured Mac results on this phone. Nothing here changes Max Plus.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        if let result {
                            Text("\(result.endpoints.trials + result.interruptions.trials) timing policies  ·  \(result.routes.count) routes")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 6)
                    DisclosureGroup("Priorities") {
                        slider("Accuracy", $settings.accuracy)
                        slider("Responsiveness", $settings.responsiveness)
                        slider("Low compute", $settings.efficiency)
                        slider("Voice naturalness", $settings.naturalness)
                        slider("Interruption sensitivity", $settings.sensitivity)
                        slider("False alarm limit", $settings.falseLimit, range: 0...25, step: 1, suffix: "%")
                        slider("Wait at least", $settings.patience, range: 160...640, step: 160, suffix: " ms")
                        Button("Reset priorities") { settings = Priorities() }
                    }
                } footer: {
                    Text("Sliders are relative weights. The search uses separate tuning and validation clips. Misses above 30% or false alarms above your limit block a policy.")
                }
                calibration
                if let result {
                    detection("Turn detection", "waveform", result.endpoints,
                              "\(bank.endpoints.count) human clips. How often would a pause end your turn too soon?")
                    detection("Interruptions", "hand.raised", result.interruptions,
                              "\(bank.interruptions.count) synthetic interruptions, acknowledgments and noise cases. Onset is provided. No live echo test.")
                    Section("Automatic placement") {
                        let goal: VoicePlacement.Goal = settings.responsiveness > settings.efficiency ? .responsive :
                            settings.efficiency > settings.responsiveness ? .conserve : .automatic
                        LabeledContent("Priority", value: goal.rawValue)
                        ForEach([false, true], id: \.self) { pressure in
                            let route = VoicePlacement.current(goal: goal, macPressure: pressure, nano: true, phonon: true)
                            VStack(alignment: .leading) {
                                Text(pressure ? "Mac under pressure" : "Mac available").foregroundStyle(.secondary)
                                Text(route.label).fontWeight(.medium)
                            }
                        }
                        Text("Preview using current iPhone resources and both engines enabled. Actual calls recheck permissions, temperature and measured transcription speed.").font(.caption)
                    }
                    routing(result)
                    voices(result)
                    Section("Max Plus protection") {
                        Label(result.protectedStatus, systemImage: "shield.lefthalf.filled").font(.subheadline)
                        Text(bank.contention.workload).font(.caption).foregroundStyle(.secondary)
                        Text("\(bank.contention.samples.count) of 32 local probes · \(bank.machine)").font(.caption)
                        Button(copied ? "Copied scores" : "Copy benchmark summary", systemImage: "doc.on.doc") {
                            UIPasteboard.general.setItems([["public.utf8-plain-text": result.summary]],
                                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
                            copied = true
                        }
                    }
                } else { ProgressView("Scoring policies…") }
            }
            .navigationTitle("Voice Lab")
            .sheet(isPresented: $matching) {
                OverlapStudy { settings.minimumOverlap = $0 }
            }
            .toolbar {
                Button("Recalculate", systemImage: "arrow.clockwise") { recalculate() }
            }
            .task(id: settings) {
                do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
                recalculate()
            }
            .onChange(of: listening.revealed) { recalculate() }
            .onChange(of: phase) { if phase == .background { profile = nil } }
            .onChange(of: session.revision) { profile = nil; calibrationIssue = false }
        }
    }

    private func recalculate() {
        let next = Recommendation(bank: bank, goals: settings, ratings: listening.revealed ? listening.scores : [:])
        withAnimation(reduced ? nil : .snappy(duration: 0.19)) { result = next }
        copied = false
    }

    private func slider(_ name: String, _ binding: Binding<Double>, range: ClosedRange<Double> = 0...100,
                        step: Double = 5, suffix: String = "") -> some View {
        VStack {
            LabeledContent(name, value: "\(Int(binding.wrappedValue))\(suffix)").font(.subheadline.monospacedDigit())
            Slider(value: binding, in: range, step: step).accessibilityLabel(name)
        }
    }

    private var calibration: some View {
        Section("Personal calibration") {
            if let profile {
                Text("\(profile.wordsPerMinute) words/min · \(profile.gaps) pauses · \(profile.clips) clips")
                    .font(.subheadline.monospacedDigit())
                Button("Use \(profile.patience) ms patience") { settings.patience = Double(profile.patience) }
            }
            Button("Measure my pauses · \(session.ready.count) recordings", systemImage: "metronome") {
                profile = Cadence.measure(session.ready.map { ($0.samples, Words.tokens($0.reference).count) })
                calibrationIssue = profile == nil
            }.disabled(session.ready.count < 3)
            Button("Calibrate interruptions · ≥\(settings.minimumOverlap) ms", systemImage: "waveform.badge.mic") {
                matching = true
            }
            Text(calibrationIssue ? "Too little clear speech. Try longer lines with natural pauses." :
                 "Record three lines with pauses and check the wording. Timing stays in this session.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func detection(_ title: String, _ symbol: String, _ race: DetectionRace, _ note: String) -> some View {
        Section {
            Label(title, systemImage: symbol).font(.headline)
            Text(race.valid ? "Within observed limits" : "Blocked by quality limits")
                .font(.subheadline.weight(.medium)).foregroundStyle(race.valid ? Color.secondary : .orange)
            ForEach(race.candidates, id: \.policy.model) { item in
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.policy.label).font(.subheadline.weight(.medium))
                    Text(item.summary).font(.caption.monospacedDigit())
                    Text(String(format: "Scoring %.1f ms · false alarm upper bound %.1f%%", item.cost, item.risk * 100))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        } footer: {
            Text(note + " First row is the training pick. Delay includes a timeout penalty for misses. The 95% upper bound assumes independent examples. Synthetic variants are correlated.")
        }
    }

    @ViewBuilder private func routing(_ result: Recommendation) -> some View {
        let first = result.routes[0]
        Section("System 1 routing") {
            ForEach(result.routes.filter { $0.prefix == first.prefix }, id: \.key) { row in
                LabeledContent(row.name, value: row.description).font(.subheadline.monospacedDigit())
            }
            Text(result.allowRouting ? "Within your error budget. Advisory only." : "Outside your error budget. Defer to Max Plus.").font(.subheadline.weight(.medium))
            Text("Scripted text prompts. Only Max Plus can answer or use tools.").font(.caption).foregroundStyle(.secondary)
        }
        Section("Speculative preparation") {
            Text(result.speculative ? "Eligible for template caching" : "Wait for the full request").font(.headline)
            ForEach(result.routes.filter { $0.name == first.name }, id: \.key) { row in
                Text("\(row.prefix)% heard · \(row.wrongPrep)/\(row.count) wrong · \(row.changed) revised")
                    .font(.subheadline.monospacedDigit())
            }
            Text(String(format: "%@ · %+.3f ms net compute saved per guess", first.name, first.net))
                .font(.caption.monospacedDigit())
            Text("Tests local template encoding against the cost of guessing on a prefix. No search, tool or external action runs.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func voices(_ result: Recommendation) -> some View {
        Section("Speech synthesis") {
            if result.rated {
                ForEach(result.voiceOrder) { voice in
                    LabeledContent(voice.name, value: String(format: "%.0f ms · %.2f×", voice.render, voice.rtf))
                        .font(.subheadline.monospacedDigit())
                }
            } else { Text("Rate the samples in Voices to reveal the ranking.") }
            Text("Full render time and compute time per second of speech. Includes command startup for Apple and Phonon.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
