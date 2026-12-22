import SwiftUI

struct Preferences: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) private var store
    // Preview captures may pin a page. Live windows follow the same navigation as the sidebar.
    var page: SettingsPage? = nil
    private var selection: SettingsPage { page ?? store.settingsPage }

    var body: some View {
        if store.locked {
            ContentUnavailableView("0xTensor is locked", systemImage: "lock").frame(
                width: 460, height: 320)
        } else {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 9) {
                        PrecisionMark(size:15)
                        Text("0xTensor").font(.headline)
                    }.padding(.horizontal, 9).padding(.bottom, 16)
                    ForEach(SettingsPage.allCases) { tab in
                        if tab == .about { Spacer() }
                        RailButton(
                            title: tab.rawValue, icon: tab.icon, selected: tab == selection
                        ) { store.settingsPage = tab }
                    }
                }.railTrack().padding(13).padding(.top, 12).frame(width: 184).background(RailSurface())
                Divider()
                VStack(spacing: 0) {
                    Text(selection.rawValue).font(.title2.weight(.semibold)).tracking(-0.4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 26).frame(height: 54)
                        .accessibilityAddTraits(.isHeader).modifier(EntryMotion(index: 0))
                    detail.modifier(EntryMotion(index: 1)).id(selection).transition(.identity)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }.background(InterfaceTheme.canvas)
            }.frame(width: 710, height: 562).tint(ui.accent)
        }
    }
    @ViewBuilder private var detail: some View {
        switch selection {
        case .general: GeneralSettings()
        case .display: AppearanceSettings()
        case .voice: VoicePreferences()
        case .answers: WidgetPreferences()
        case .search: SearchPreferences()
        case .privacy: PrivacySettings()
        case .phone: PhoneSettings()
        case .about: AboutSettings()
        }
    }
}

private struct GeneralSettings: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) private var store
    private func shortcut(_ title: String, _ keys: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(keys).font(.system(size: ui.type.detail, weight: .medium, design: .default))
                .foregroundStyle(.secondary).monospacedDigit()
        }
    }
    @AppStorage("menuBar") private var menuBar = false
    private var effort: Binding<String> {
        Binding(get: { store.defaultEffort.rawValue }, set: {
            if let effort = Effort(rawValue: $0) { store.defaultEffort = effort }
        })
    }
    var body: some View {
        SettingsList {
            SettingsGroup(
                "New chats",
                note:
                    "Chats start in Local mode. Auto lets the model choose how much time to spend thinking."
            ) {
                HStack(spacing: ui.layout.gap) {
                    Image(systemName: "sparkles").foregroundStyle(ui.accent).frame(width: 18)
                    Text("Thinking")
                    Spacer()
                    Picker("Thinking", selection: effort) {
                        ForEach(Effort.allCases) { e in
                            Label(e.label, systemImage: e.icon).tag(e.rawValue)
                        }
                    }.labelsHidden().fixedSize().disabled(store.catalog.switching)
                }.padding(ui.layout.padding)
            }
            SettingsGroup(
                "On your Mac",
                note:
                    "The display indicator shows activity without revealing chat text. It follows your Mac’s Reduce Motion setting."
            ) {
                SettingToggle("Show 0xTensor in the menu bar", "menubar.rectangle", $menuBar)
                SettingDivider()
                PresenceSettings()
            }
            SettingsGroup("Keyboard shortcuts") {
                VStack(spacing: ui.layout.inset) {
                    shortcut("New chat", "⌘N")
                    shortcut("Search chats", "⌘K")
                    shortcut("Focus message", "⌘L")
                    shortcut("Models", "⌥⌘L")
                }.padding(15)
            }
        }
    }
}

private struct PrivacySettings: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) private var store
    @AppStorage("autoLock") private var autoLock = false
    @AppStorage("memory") private var memory = true
    @AppStorage("recall") private var recall = false
    @AppStorage(MLXPrefix.preference) private var reusePrefix = false
    @State private var confirm = false
    var body: some View {
        SettingsList {
            SettingsGroup(
                "App lock",
                note: "Locking stops generation. Use Touch ID or your Mac password to unlock."
            ) {
                SettingToggle("Lock on launch and when switching apps", "lock", $autoLock)
            }
            SettingsGroup(
                "Local memory", note: "Online and temporary chats never use saved notes or past chats."
            ) {
                SettingToggle("Use saved notes in local chats", "brain", $memory)
                    .onChange(of: memory) { _, _ in store.engine.clearPrefix() }
                SettingDivider()
                SettingToggle("Recall relevant past chats", "clock.arrow.circlepath", $recall)
                    .disabled(!memory)
                    .onChange(of: recall) { _, _ in store.engine.clearPrefix() }
            }
            SettingsGroup(
                "MLX-LM follow-ups",
                note: "Keep up to 64 MiB of prompt state in memory for 90 seconds in the current saved text chat. Switching chats or locking clears it. Max Plus uses a separate engine."
            ) {
                SettingToggle("Reuse matching prompts", "bolt", $reusePrefix)
                    .onChange(of: reusePrefix) { _, enabled in
                        if !enabled { store.engine.clearPrefix() }
                    }
            }
            SettingsGroup(
                "Chat history",
                note:
                    "Keychain protects the encryption key for chats and files. Deleting history keeps your saved notes, browser history and the engine’s prompt cache. The cache can include temporary prompts."
            ) {
                HStack {
                    Label(
                        "\(store.saved.count) saved chats", systemImage: "bubble.left.and.bubble.right")
                    Spacer()
                    Button("Delete all chats…", role: .destructive) { confirm = true }
                        .disabled(
                            store.busy || store.importing || !store.ready || store.library.chats.isEmpty)
                }.padding(ui.layout.padding)
            }
        }.alert("Delete every native conversation?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) {}
            Button("Delete all chats", role: .destructive) { store.clearChats() }
        } message: {
            Text("This permanently removes the chats and their attachments from this app.")
        }
    }
}

private struct AboutSettings: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) private var store
    var body: some View {
        ScrollView {
        VStack(spacing: ui.layout.padding) {
            PrecisionBloom(size:104,textured:true)
            Text("0xTensor").font(.system(size: ui.type.brand, weight: .semibold, design: .default))
            let version =
                Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            Text("Version \(version ?? "—")  ·  Apple silicon").foregroundStyle(.secondary)
            Text("\(store.engineStatus.model)\n\(store.engineStatus.provider)")
                .multilineTextAlignment(.center).lineSpacing(4)
            HStack {
                Button("Open web app") { store.engine.openWeb() }.disabled(!store.engine.online)
                Button("Open-source notices") {
                    if let url = Bundle.main.url(forResource: "Notices", withExtension: "txt") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            UpdateSettings().padding(.top, 6)
        }.padding(.vertical, 20).frame(maxWidth: .infinity)
        }
    }
}
