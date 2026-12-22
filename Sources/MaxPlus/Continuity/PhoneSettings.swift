import SwiftUI

struct PhoneSettings: View {
    @Environment(Workspace.self) private var store
    @Environment(\.tensorTheme) private var ui
    @State private var forgetting = false
    private var host: PhoneHost { store.phone }

    var body: some View {
        @Bindable var policy = host.settings
        SettingsList {
            PhoneConnection(host: host, canEnable: store.acceptsCommands) { host.enable(store) }
            SettingsGroup("Connection", note: "Only a previously paired iPhone can reconnect. Locking or sleeping suspends sharing. Pause keeps it off until you enable it again.") {
                SettingToggle("Resume sharing on launch and unlock", "arrow.triangle.2.circlepath",
                              $policy.automatic)
            }
            SettingsGroup("iPhone permissions", note: "Switch off sending for read-only chat history. Choose where to transcribe in iPhone Dictation settings. Automatic routing can send audio here. System keyboard dictation is independent.") {
                SettingToggle("Send messages", "paperplane", $policy.access.send)
                SettingDivider()
                SettingToggle("Use the in-app microphone", "mic", $policy.access.dictation)
                    .disabled(!policy.access.send)
                SettingDivider()
                SettingToggle("Allow transcription on this Mac", "macbook", $policy.access.macSpeech)
                    .disabled(!policy.access.send || !policy.access.dictation)
                if policy.access.permitsSpeech {
                    Text(store.phoneSpeech.map { "Mac provider · " + $0.name } ??
                         "Choose Nano or Local API in Settings → Voice to receive audio.")
                        .font(.callout).foregroundStyle(InterfaceTheme.muted).padding(.horizontal, ui.layout.padding)
                        .padding(.bottom, ui.layout.inset)
                }
                SettingDivider()
                SettingToggle("Change thinking effort", "brain", $policy.access.effort)
                    .disabled(!policy.access.send)
                SettingDivider()
                SettingToggle("Request interactive answers", "chart.bar", $policy.access.cards)
                    .disabled(!policy.access.send)
                SettingDivider()
                SettingToggle("Offer chats and drafts", "arrow.right.square", $policy.access.handoff)
                SettingDivider()
                SettingToggle("Accept camera images", "camera", $policy.access.camera).disabled(!policy.access.handoff)
                SettingDivider()
                SettingToggle("Accept document scans", "doc.viewfinder", $policy.access.documents).disabled(!policy.access.handoff)
                SettingDivider()
                SettingToggle("Suggest local edits on iPhone", "text.badge.checkmark", $policy.access.assistance)
            }
            SettingsGroup("Model access", note: "Switching changes the active model on both devices. Only idle, verified local engines can switch. Unchecked models cannot receive phone messages.") {
                Picker("Access", selection: $policy.access.scope) {
                    ForEach(PhonePermissions.Scope.allCases, id: \.self) { scope in
                        Text(scope.rawValue).tag(scope)
                    }
                }.padding(ui.layout.padding).disabled(!policy.access.send)
                if policy.access.scope == .selected {
                    ForEach(policy.inventory) { source in
                        SettingDivider()
                        SettingToggle(policy.descriptor(source, in: store).name, "cpu", Binding(
                            get: { policy.access.selected.contains(source.id) },
                            set: { value in
                                if value { policy.access.selected.insert(source.id) }
                                else { policy.access.selected.remove(source.id) }
                            }
                        ))
                    }
                    if !policy.inventory.contains(where: { $0.id == store.phoneModelID }) {
                        SettingDivider()
                        let active = store.phoneModelID
                        SettingToggle(store.engineStatus.model, "cpu", Binding(
                            get: { policy.access.selected.contains(active) },
                            set: { on in
                                if on { policy.access.selected.insert(active) }
                                else { policy.access.selected.remove(active) }
                            }
                        ))
                    }
                }
            }
            SettingsGroup("Device access", note: "Forget this iPhone to revoke the pairing key and reset its permissions.") {
                HStack {
                    Label("Pairing key", systemImage: "key")
                    Spacer()
                    Button("Forget iPhone…", role: .destructive) { forgetting = true }
                }.padding(ui.layout.padding)
            }
        }
        .onAppear { policy.refresh(store) }
        .onChange(of: policy.access.handoff) { _, enabled in
            if !enabled { store.phoneOffer = nil; store.incomingDraft = nil; store.microphoneTicket = nil }
        }
        .onDisappear { if host.invitation != nil { host.pause() } }
        .alert("Revoke iPhone access?", isPresented: $forgetting) {
            Button("Forget iPhone", role: .destructive) { host.forget() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Chat history stays on this Mac. Scan a new code to reconnect.") }
    }
}
