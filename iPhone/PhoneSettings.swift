import SwiftUI

struct PhoneSettings: View {
    let session: Companion
    @Environment(PhonePreferences.self) private var preferences
    @Environment(\.phoneUI) private var ui
    @Environment(\.dismiss) private var dismiss
    @State private var forget = false
    @State private var reset = false

    var body: some View {
        @Bindable var preferences = preferences
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: ui.gap) {
                        HStack(spacing: 8) {
                            Bloom(size: 19).foregroundStyle(ui.accent)
                            Text("Precision Bloom").font(.subheadline.weight(.semibold))
                            Spacer()
                            ActivityInk(motif: .settled, width: 44)
                        }
                        Text("Small details, clear answers.").font(ui.type)
                    }.padding(ui.gap).background(ui.accent.opacity(0.06), in: .rect(cornerRadius: ui.radius))
                    picker("Appearance", $preferences.values.appearance).pickerStyle(.segmented)
                    HStack {
                        Text("Accent").font(.subheadline)
                        Spacer(minLength: 4)
                        ForEach(PhoneChoices.Accent.allCases, id: \.self) { color in
                            let selected = color == preferences.values.accent
                            Button {
                                preferences.values.accent = color
                            } label: {
                                Circle().fill(ui.color(color)).frame(width: 26, height: 26)
                                    .overlay { if selected { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(ui.paper) } }
                                    .frame(maxWidth: 44, minHeight: 44).contentShape(Rectangle())
                            }.buttonStyle(TouchFeedback()).accessibilityLabel(color.rawValue.capitalized)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    picker("Spacing", $preferences.values.spacing)
                    picker("Corners", $preferences.values.corners)
                } header: { Text("Interface") }
                Section("Reading") {
                    Toggle(isOn: $preferences.values.historyPreviews) {
                        Text("Chat previews")
                        Text("Larger rows with your last message under each title.")
                    }
                    picker("Text size", $preferences.values.size)
                    picker("Typeface", $preferences.values.face)
                    Toggle("Format Markdown", isOn: $preferences.values.markdown)
                    Toggle("Wrap long code lines", isOn: $preferences.values.wrapCode)
                    Toggle("Show generation speed", isOn: $preferences.values.stats)
                }
                Section {
                    if session.editorVisible {
                        NavigationLink("Personal vocabulary") { VocabularyEditor(session: session) }
                    }
                    Picker("Transcribe on", selection: Binding(
                        get: { session.speechSelection },
                        set: { choice in
                            session.dictation.cancel()
                            preferences.values.speechChoice = choice == "mac" ? session.speechRoute?.id :
                                ["phone", "nano", "automaticNano"].contains(choice) ? choice : nil
                        })) {
                        if session.chooseSpeech { Text("Ask on next use").tag("ask") }
                        if session.offersAutomatic || session.automaticNano { Text("Automatic · Nano").tag("automaticNano") }
                        if PhoneNano.installed { Text("iPhone · Nano").tag("nano") }
                        Text("iPhone · Apple").tag("phone")
                        if session.speechRoute != nil { Text("Paired Mac").tag("mac") }
                    }.disabled(session.dictation.active || !session.editorVisible)
                } header: { Text("Dictation") } footer: {
                    if session.automaticNano {
                        Text("Choose before recording. This iPhone or Nano on your paired Mac may process the audio. Offline dictation stays here.")
                    } else if session.controls?.dictation != true {
                        Text("Check microphone access on the paired Mac.")
                    } else if let route = session.speechRoute {
                        Text("Mac · " + route.name + ". After you finish, your audio travels over encrypted Wi-Fi to the paired Mac. iPhone mode keeps audio here.")
                    } else {
                        Text("For Mac dictation, enable transcription in Mac Settings → iPhone and select Nano or a local API under Voice.")
                    }
                }
                Section("Replies") {
                    Picker("Thinking", selection: $preferences.values.effort) {
                        ForEach(PhoneChoices.Effort.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .disabled(!session.allowsEffort)
                    Toggle("Interactive answers", isOn: $preferences.values.cards).disabled(!session.allowsCards)
                    Toggle("Follow new text", isOn: $preferences.values.follow)
                    picker("Motion", $preferences.values.motion)
                    Toggle("Haptic feedback", isOn: $preferences.values.haptics)
                }
                Section {
                    Toggle("Reconnect automatically", isOn: $preferences.values.reconnect)
                    Toggle("Resume last conversation", isOn: $preferences.values.resume)
                    if session.phase == .online {
                        Button("Lock now", systemImage: "lock") { dismiss(); session.lock() }
                    }
                    Button("Forget Mac…", systemImage: "macbook", role: .destructive) { forget = true }
                } header: { Text("Continuity") } footer: {
                    Text("Chats are stored on your Mac. Unsent drafts are encrypted on this iPhone and excluded from backups. Reconnecting never resends a message.")
                }
                Section {
                    Button("Restore defaults…") { reset = true }
                    Text("0xTensor  ·  Build " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden).background(ui.rail)
            .tint(ui.choices.accent == .graphite ? PhoneStyle.tone(0x37383d, 0x818590) : ui.accent)
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() }.fontWeight(.semibold) }
            .confirmationDialog("Remove this pairing?", isPresented: $forget) {
                Button("Forget Mac", role: .destructive) { session.forget(); dismiss() }
            } message: { Text("This removes the key and all unsent iPhone drafts. Your chats stay on the Mac.") }
            .confirmationDialog("Restore settings?", isPresented: $reset) {
                Button("Restore defaults") { preferences.values = .init() }
            } message: { Text("This keeps your pairing and chats.") }
        }
    }

    private func picker<T: CaseIterable & Hashable & RawRepresentable>(_ title: String, _ value: Binding<T>) -> some View where T.RawValue == String {
        Picker(title, selection: value) {
            ForEach(Array(T.allCases), id: \.self) { Text($0.rawValue.capitalized).tag($0) }
        }
    }
}
