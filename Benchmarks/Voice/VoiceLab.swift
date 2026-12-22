import SwiftUI

@main struct VoiceLab: App {
    var body: some Scene { WindowGroup { LabWorkspace() } }
}

struct Studio: View {
    let session: Session
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @FocusState private var editing: Bool
    @State private var clearing = false
    private var clip: Take { session.takes[session.index] }
    private var accent: Color { .indigo }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Recordings").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                        Spacer()
                        if editing { Button("Done") { editing = false }.fontWeight(.semibold) }
                        else { Button("Clear") { clearing = true }.disabled(session.busy) }
                    }.padding(.horizontal, 20).padding(.top, 14)
                    content
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: session.scores.count) { _, count in
                if count > 0 { withAnimation(reduced ? nil : .snappy) { proxy.scrollTo("results", anchor: .top) } }
            }
        }
        .confirmationDialog("Erase all takes and scores?", isPresented: $clearing) {
            Button("Erase session", role: .destructive) { session.clear() }
        }
        .privacySensitive()
        .onChange(of: phase) { _, next in
            if next == .inactive && session.recording { session.cancel() }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Image(systemName: "waveform.badge.mic").font(.title2)
                Text("ON DEVICE   /   ENGLISH").font(.caption.monospaced().bold())
                Spacer()
                Text("\(session.ready.count) / 6").font(.caption.monospacedDigit())
            }.foregroundStyle(accent)
            Text("Read each line naturally. Both engines hear the same take. Edit the words to match what you actually said.")
                .font(.subheadline).foregroundStyle(.secondary)
            capture
            if let problem = session.problem { Text(problem).foregroundStyle(.red).font(.footnote) }
            if let progress = session.progress {
                HStack {
                    ProgressView()
                    Text(progress).font(.callout)
                    Spacer()
                    Button("Stop") { session.cancel() }
                }
            } else {
                Button {
                    editing = false
                    session.run()
                } label: {
                    Text("Compare \(session.ready.count) \(session.ready.count == 1 ? "clip" : "clips")")
                        .fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 36)
                }.buttonStyle(.borderedProminent).disabled(session.busy || session.ready.isEmpty ||
                    session.takes.contains { !$0.samples.isEmpty && !$0.ready })
            }
            if !session.scores.isEmpty { results }
            Text("For personal calibration, record at least three lines with natural pauses. Open Tune before leaving the app.").font(.footnote)
            Text("Audio stays in memory until you clear it or leave the app. Apple may download English speech assets on the first run. Whisper Base is bundled.")
                .font(.footnote).foregroundStyle(.secondary)
        }.padding(20)
    }

    private var capture: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 4) {
                ForEach(session.takes) { take in
                    Button {
                        editing = false
                        session.index = take.id
                    } label: {
                        Group {
                            if take.ready { Image(systemName: "checkmark").bold() }
                            else { Text("\(take.id + 1)").monospacedDigit() }
                        }.frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(take.id == session.index ? Color.white : accent)
                            .background(take.id == session.index ? accent : accent.opacity(0.08), in: .circle)
                    }.accessibilityLabel("Clip \(take.id + 1)" + (take.ready ? ", ready" : ""))
                }
            }.disabled(session.busy)
            TextField("Add the exact words of your own prompt", text: Binding(
                get: { clip.reference }, set: {
                    session.takes[session.index].reference = String($0.prefix(600))
                    session.scores = []
                }), axis: .vertical)
                .font(.title3.weight(.medium)).lineLimit(3...9).focused($editing)
                .autocorrectionDisabled().disabled(session.busy)
            Divider()
            HStack {
                Button {
                    editing = false
                    if session.recording { session.stop() } else { session.start() }
                } label: {
                    Label(session.recording ? "Stop" : clip.samples.isEmpty ? "Record" : "Retake",
                          systemImage: session.recording ? "stop.fill" : "mic.fill")
                        .font(.headline).frame(minHeight: 44)
                }.foregroundStyle(session.recording ? .red : accent)
                    .disabled(session.progress != nil || session.preparing)
                Spacer()
                if session.recording {
                    Text(timerInterval: Date.now...Date.now.addingTimeInterval(Double(PCM.limit)), countsDown: true)
                        .monospacedDigit().frame(width: 70)
                } else {
                    Text(clip.samples.isEmpty ? "20 s max" : String(format: "%.1f s", clip.duration))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    if session.index < 5 {
                        Button("Next") { session.index += 1 }.disabled(session.busy)
                    }
                }
            }
        }.padding(16).background(accent.opacity(0.055), in: .rect(cornerRadius: 20))
    }

    @ViewBuilder private var results: some View {
        Text("Results").font(.title2.bold()).id("results")
        ForEach(session.scores) { score in
            VStack(alignment: .leading, spacing: 8) {
                Text(score.id).font(.headline).foregroundStyle(accent)
                Text(score.summary(session.ready)).monospacedDigit().lineSpacing(5)
            }.frame(maxWidth: .infinity, alignment: .leading)
                .padding().background(accent.opacity(0.06), in: .rect(cornerRadius: 16))
        }
        Button("Copy scores only", systemImage: "doc.on.doc") {
            UIPasteboard.general.setItems([["public.utf8-plain-text": session.summary]],
                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
        }
        Text("Lower word error rate is better. Two passes count each clip twice. Case and punctuation are ignored. Number formatting can count as an error. Check the transcripts below.")
        ForEach(session.ready) { take in
            DisclosureGroup("Clip \(take.id + 1) · \(String(format: "%.1f", take.duration)) s") {
                VStack(alignment: .leading, spacing: 9) {
                    Text(verbatim: take.reference).bold()
                    ForEach(session.scores) { score in
                        Text(score.id).foregroundStyle(accent)
                        ForEach(Array(score.reads.filter { $0.take == take.id }.enumerated()), id: \.offset) { _, read in
                            Text(verbatim: "\(Int(read.milliseconds.rounded())) ms  ·  \(read.text.isEmpty ? "No words" : read.text)")
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
            }
        }
        Text("Warm latency measures a complete recording through final text, excluding recording time. Setup averages two engine loads. Memory is sampled every 10 ms in Voice Lab only. Peak and growth show the largest values across passes. Apple services may use additional memory.").font(.footnote).foregroundStyle(.secondary)
    }
}
