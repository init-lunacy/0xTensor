import SwiftUI

struct VoicePreferences: View {
    @Environment(Workspace.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        @Bindable var voice = store.voice
        SettingsList {
            SettingsGroup(
                "Read aloud",
                note: voice.provider == "system"
                    ? "Uses voices installed on this Mac. Max Plus does not download voice models."
                    : "Use a local server configured for offline speech. It controls its own network access."
            ) {
                VStack(alignment: .leading, spacing: 15) {
                    Picker("Read aloud", selection: $voice.provider) {
                        Text("System voices").tag("system")
                        Text("Local speech server").tag("local")
                    }.labelsHidden().pickerStyle(.segmented)
                    if voice.provider == "system" {
                        VoiceSelector()
                    } else {
                        TextField("Endpoint", text: $voice.endpoint).textFieldStyle(.roundedBorder)
                            .help("An OpenAI-compatible audio/speech endpoint on 127.0.0.1 or [::1].")
                        if (try? VoicePolicy.endpoint(voice.endpoint)) == nil {
                            Label(
                                "Enter a local speech URL on 127.0.0.1 or [::1].",
                                systemImage: "exclamationmark.triangle"
                            )
                            .font(.callout).foregroundStyle(.orange)
                        }
                        HStack {
                            TextField("Model", text: $voice.model)
                            TextField("Voice", text: $voice.localVoice)
                        }.textFieldStyle(.roundedBorder)
                    }
                    HStack {
                        Text("Speed")
                        Slider(value: $voice.speed, in: 0.5...1.5, step: 0.1)
                        Text(voice.speed.formatted(.number.precision(.fractionLength(1))) + "×")
                            .monospacedDigit().frame(width: 38)
                    }
                    HStack {
                        Button(
                            voice.active ? "Stop voice" : "Preview voice",
                            systemImage: voice.active ? "stop.fill" : "speaker.wave.2"
                        ) {
                            if voice.active {
                                voice.stop()
                            } else {
                                voice.speak(
                                    "Hello. Your voice stays on this Mac.",
                                    pressure: store.engine.stats?.memory_pressure,
                                    thermal: store.engine.stats?.thermal_state)
                            }
                        }
                        Spacer()
                        if voice.preparing { ProgressView().controlSize(.small) }
                        Text(
                            voice.listening
                                ? "Listening…"
                                : voice.speaking ? "Speaking…" : voice.preparing ? "Preparing…" : "Ready"
                        )
                        .foregroundStyle(.secondary).font(.callout)
                    }
                }.padding(15)
            }
            SettingsGroup("Dictation") {
                Label("On-device dictation", systemImage: "mic").fontWeight(.medium)
                    .padding(.horizontal, 14).padding(.top, 14)
                Text(
                    "Use the microphone beside your message. Dictation requires on-device language support. macOS asks for microphone and speech access when you start. Recording stops after one minute."
                )
                .font(.callout).foregroundStyle(.secondary).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true).padding(14)
            }
            if let issue = voice.issue {
                Label(issue, systemImage: "exclamationmark.circle")
                    .font(.callout).foregroundStyle(.orange).textSelection(.enabled)
            }
        }.animation(reduce ? nil : Motion.reveal, value: voice.provider)
            .onChange(of: voice.provider) { _, _ in voice.stop() }
            .disabled(store.locked)
    }
}

private struct VoiceSelector: View {
    @Environment(Workspace.self) private var store
    var body: some View {
        let voice = store.voice
        let voices = voice.voices
        let current = voices.first { $0.identifier == voice.voiceID }
        HStack {
            Text("Voice")
            Spacer()
            Menu {
                Button("System default") { voice.voiceID = "" }
                Divider()
                ForEach(voices, id: \.identifier) { item in
                    Button {
                        voice.voiceID = item.identifier
                    } label: {
                        if voice.voiceID == item.identifier {
                            Label("\(item.name) · \(item.language)", systemImage: "checkmark")
                        } else {
                            Text("\(item.name) · \(item.language)")
                        }
                    }
                }
            } label: {
                HStack {
                    Text(current.map { "\($0.name) · \($0.language)" } ?? "System default")
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }.lineLimit(1).foregroundStyle(Color.iris)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
    }
}

struct DictateButton: View {
    @Environment(Workspace.self) private var store
    @State private var initialText = ""
    @State private var lastInsertedText = ""
    @State private var target: UUID?
    @State private var issueVisible = false
    var body: some View {
        Glyph(
            store.voice.listening ? "stop.circle.fill" : "mic",
            store.voice.listening ? "Stop dictation" : "Dictate on this Mac"
        ) {
            if store.voice.active {
                store.voice.stop()
                return
            }
            initialText = store.draft.text
            lastInsertedText = initialText
            target = store.selection
            store.voice.dictate(
                pressure: store.engine.stats?.memory_pressure, thermal: store.engine.stats?.thermal_state
            ) { words in
                guard !store.locked, target == store.selection, store.draft.text == lastInsertedText
                else {
                    store.voice.stop()
                    return
                }
                let next =
                    initialText
                    + (initialText.isEmpty || initialText.hasSuffix(" ") || initialText.hasSuffix("\n")
                        ? "" : " ") + words
                lastInsertedText = next
                store.draft.text = next
            }
        }
        .foregroundStyle(store.voice.listening ? Color.iris : Color.secondary)
        .disabled(store.locked)
        .onChange(of: store.selection) { _, _ in
            if store.voice.listening || store.voice.preparing { store.voice.stop() }
        }
        .onChange(of: store.draft.text) { _, value in
            if store.voice.listening && value != lastInsertedText { store.voice.stop() }
        }
        .onChange(of: store.voice.issue) { _, value in issueVisible = value != nil }
        .popover(isPresented: $issueVisible) {
            Text(store.voice.issue ?? "").font(.callout).padding(16).frame(width: 300)
        }
    }
}

struct SpeakButton: View {
    @Environment(Workspace.self) private var store
    let text: String
    var body: some View {
        Glyph(
            store.voice.speaking || store.voice.preparing ? "stop.fill" : "speaker.wave.2",
            store.voice.speaking || store.voice.preparing ? "Stop voice" : "Read aloud"
        ) {
            if store.voice.active {
                store.voice.stop()
            } else {
                store.voice.speak(
                    text, pressure: store.engine.stats?.memory_pressure,
                    thermal: store.engine.stats?.thermal_state)
            }
        }.disabled(store.locked || store.lab.running || text.isEmpty)
    }
}
