import SwiftUI

struct Preferences: View {
    @Environment(Workspace.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var page: SettingsPage
    @Namespace private var scope
    init(page: SettingsPage = .general) { _page = State(initialValue: page) }

    var body: some View {
        if store.locked {
            ContentUnavailableView("0xTensor is locked", systemImage: "lock").frame(
                width: 460, height: 320)
        } else {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 9) {
                        Bloom(size: 28)
                        Text("0xTensor").font(.headline)
                    }.padding(.horizontal, 9).padding(.bottom, 16)
                    ForEach(SettingsPage.allCases) { tab in
                        if tab == .about { Spacer() }
                        RailButton(
                            title: tab.rawValue, icon: tab.icon, selected: tab == page,
                            tint: tab.tint, scope: scope
                        ) { page = tab }
                    }
                }.padding(13).padding(.top, 12).frame(width: 184).background(RailSurface())
                Divider()
                VStack(spacing: 0) {
                    Text(page.rawValue).font(.title2.weight(.semibold)).tracking(-0.4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 26).frame(height: 62)
                        .accessibilityAddTraits(.isHeader)
                    detail.id(page).transition(.opacity)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }.background(Color(nsColor: .windowBackgroundColor))
                    .animation(reduce ? nil : Motion.reveal, value: page)
            }.frame(width: 710, height: 562).tint(Color.iris)
        }
    }
    @ViewBuilder private var detail: some View {
        switch page {
        case .general: GeneralSettings()
        case .display: AppearanceSettings()
        case .voice: VoicePreferences()
        case .answers: WidgetPreferences()
        case .search: SearchPreferences()
        case .privacy: PrivacySettings()
        case .about: AboutSettings()
        }
    }
}

private struct GeneralSettings: View {
    private func shortcut(_ title: String, _ keys: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(keys).font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary).monospacedDigit()
        }
    }
    @AppStorage("menuBar") private var menuBar = false
    @AppStorage("defaultEffort") private var effort = "auto"
    var body: some View {
        SettingsList {
            SettingsGroup(
                "New chats",
                note:
                    "Chats start in Local mode. Auto lets the model choose how much time to spend thinking."
            ) {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles").foregroundStyle(Color.iris).frame(width: 18)
                    Text("Thinking")
                    Spacer()
                    Picker("Thinking", selection: $effort) {
                        ForEach(Effort.allCases) { e in
                            Label(e.label, systemImage: e.icon).tag(e.rawValue)
                        }
                    }.labelsHidden().fixedSize()
                }.padding(14)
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
                VStack(spacing: 12) {
                    shortcut("New chat", "⌘N")
                    shortcut("Search chats", "⌘K")
                    shortcut("Focus message", "⌘L")
                    shortcut("Model Studio", "⌥⌘M")
                }.padding(15)
            }
        }
    }
}

private struct PrivacySettings: View {
    @Environment(Workspace.self) private var store
    @AppStorage("autoLock") private var autoLock = false
    @AppStorage("memory") private var memory = true
    @AppStorage("recall") private var recall = false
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
                SettingDivider()
                SettingToggle("Recall relevant past chats", "clock.arrow.circlepath", $recall)
                    .disabled(!memory)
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
                }.padding(14)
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
    @Environment(Workspace.self) private var store
    @State private var hover = false
    var body: some View {
        ScrollView {
        VStack(spacing: 14) {
            Bloom(size: 78, active: hover).onHover { hover = $0 }
            Text("0xTensor").font(.system(size: 27, weight: .semibold, design: .rounded))
            let version =
                Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            Text("Version \(version ?? "—")  ·  Apple silicon").foregroundStyle(.secondary)
            Text("\(store.engine.profile.label)\n\(store.engine.profile.serviceLabel)")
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
