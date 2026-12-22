import AppIntents
import AVFAudio
import SwiftUI

@main struct TensorApp: App {
    init() { VoiceNotice.discardOrphans() }
    var body: some Scene { WindowGroup { PhoneHome() } }
}

struct TensorShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenDraft(), phrases: ["Open a draft in \(.applicationName)"],
                    shortTitle: "Open draft", systemImageName: "mic")
        AppShortcut(intent: ContinueChat(), phrases: ["Continue chatting in \(.applicationName)"],
                    shortTitle: "Continue chat", systemImageName: "bubble.left.and.bubble.right")
    }
}

private struct PhoneHome: View {
    @State private var session = Companion()
    @State private var scan = false
    @State private var settings = false
    @Environment(\.scenePhase) private var scene
    @Environment(\.isSceneCaptured) private var captured
    @Environment(\.accessibilityReduceMotion) private var systemReduced
    private var choices: PhoneChoices { session.preferences.values }
    private var ui: PhoneStyle { .init(choices: choices, reduced: systemReduced || choices.motion == .reduced) }

    var body: some View {
        NavigationStack {
            Group {
                if session.editorVisible {
                    LibraryView(session: session)
                        .navigationDestination(isPresented: Binding(get: { session.reading }, set: { show in
                            if !show && session.reading { session.back() }
                        })) {
                            Conversation(session: session, settings: $settings)
                                .navigationBarBackButtonHidden(session.sending)
                        }
                } else {
                    PhoneWelcome(phase: session.phase, recovering: session.recovering,
                                 retry: session.issue != nil, unlock: unlock, scan: startScan, cancel: session.lock)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "slider.horizontal.3") { settings = true }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .id(session.editorVisible)
        .safeAreaInset(edge: .top, spacing: 0) {
            if session.editorVisible {
                HStack(spacing: 8) {
                    if session.saveFailed {
                        Button("Draft couldn’t be saved · Retry") { session.checkpoint() }
                    } else if let ticket = session.controls?.microphone, session.phase == .online, !session.dictation.active {
                        Button("Dictate into Mac draft", systemImage: "mic.badge.plus") {
                            if !session.reading { session.select(nil) }
                            session.dictate(ticket: ticket)
                        }.disabled(session.chooseSpeech || !session.allowsMic)
                    } else if session.phase == .disconnected {
                        Button("Offline · Reconnect", systemImage: "wifi.slash") { session.reconnect() }
                    } else if session.phase == .connecting || session.checkingDelivery {
                        ActivityInk(motif: .loading, width: 36)
                        Text(session.phase == .connecting ? "Connecting to Mac…" : "Checking delivery…")
                    }
                }.font(.footnote).foregroundStyle(ui.accent)
                    .padding(.horizontal, ui.inset)
                    .animation(ui.motion, value: session.phase)
                    .animation(ui.motion, value: session.controls?.microphone)
                    .animation(ui.motion, value: session.checkingDelivery)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let issue = session.issue {
                HStack {
                    Text(issue).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Dismiss", systemImage: "xmark.circle.fill") { session.issue = nil }
                        .labelStyle(.iconOnly).frame(width: 40, height: 40)
                }.padding(.horizontal, 12).background(.thinMaterial, in: .rect(cornerRadius: ui.radius)).padding(.horizontal)
            }
        }
        .sheet(isPresented: $settings) {
            PhoneSettings(session: session).presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $scan) {
            NavigationStack {
                PairScanner { value in
                    guard scan else { return }
                    scan = false
                    if scene == .active && !captured && session.phase == .unpaired { session.pair(value) }
                } unavailable: {
                    guard scan else { return }
                    scan = false
                    if session.phase == .unpaired { session.issue = "The camera is unavailable. Check Camera access in Settings." }
                }
                .safeAreaInset(edge: .bottom) {
                    Label("Use the code in Connect iPhone on your Mac.", systemImage: "macbook")
                        .font(.subheadline.weight(.medium)).padding().frame(maxWidth: .infinity)
                        .background(.regularMaterial)
                }
                .navigationTitle("Scan Mac code")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Cancel") { scan = false } }
            }
        }
        .privacySensitive()
        .overlay {
            if scene != .active || captured {
                ui.paper.ignoresSafeArea().overlay { Bloom(size: 54).foregroundStyle(ui.ink) }
            }
        }
        .environment(\.phoneUI, ui)
        .environment(session.preferences)
        .tint(ui.accent)
        .preferredColorScheme(choices.appearance == .system ? nil : choices.appearance == .dark ? .dark : .light)
        .onChange(of: PhoneEntry.shared.pending, initial: true) { handleEntry() }
        .onChange(of: session.recovering) { handleEntry() }
        .onChange(of: choices.historyPreviews) { session.changePreviews() }
        .onChange(of: scene) { _, phase in
            if phase == .active { handleEntry() }
            else if phase == .background { secure() }
            else if phase == .inactive && session.dictation.state == .recording { session.dictation.finish() }
        }
        .onChange(of: session.phase) { previous, next in
            if previous == .online && next != .online { settings = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            Task { await PhoneNano.shared.release() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
            if session.dictation.active { session.dictation.finish() }
        }
        .onChange(of: captured) { _, recording in
            if recording { secure() }
        }
        .sensoryFeedback(.success, trigger: session.phase) { from, to in
            choices.haptics && from == .connecting && to == .online
        }
        #if DEBUG && targetEnvironment(simulator)
        .task {
            if CommandLine.arguments.contains("--pair-preview") {
                session.pairingPreview(verify: CommandLine.arguments.contains("--verify"))
            }
            if CommandLine.arguments.contains("--fixture") { await session.simulate() }
            if CommandLine.arguments.contains("--showcase") { session.showcase() }
            if CommandLine.arguments.contains("--voice-demo") { await session.voiceFixture() }
            if CommandLine.arguments.contains("--listing") { session.showcase(listing: true) }
            if CommandLine.arguments.contains("--preferences") { settings = true }
        }
        #endif
    }

    private func handleEntry() {
        guard let entry = PhoneEntry.shared.pending, scene == .active, !captured,
              session.phase == .online, !session.recovering else { return }
        PhoneEntry.shared.pending = nil
        guard !settings, !scan else { return }
        session.open(entry)
    }

    private func secure() {
        PhoneEntry.shared.pending = nil
        scan = false
        settings = false
        session.lock()
    }

    private func unlock() {
        guard !captured else { return }
        Task { await session.unlock() }
    }

    private func startScan() {
        Task {
            let allowed = await scannerAllowed()
            guard session.phase == .unpaired, !captured else { return }
            if allowed { scan = true }
            else { session.issue = "Allow Camera access in Settings and use a supported iPhone." }
        }
    }
}

/// Authentication, camera access and navigation stay in PhoneHome. This screen only presents the current step.
struct PhoneWelcome: View {
    @Environment(\.phoneUI) private var ui
    let phase: Companion.Phase
    let recovering: Bool
    let retry: Bool
    let unlock: () -> Void
    let scan: () -> Void
    let cancel: () -> Void

    private var mark: DeviceLinkMark.State {
        switch phase {
        case .connecting, .opening: .linking
        case .verify, .online: .verified
        default: .idle
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Bloom(size: 58).foregroundStyle(ui.ink)
                DeviceLinkMark(state: mark, reduced: ui.reduced, size: 32)
                    .foregroundStyle(ui.accent)
                    .background {
                        PetalField(ink: ui.accent).frame(width: 260, height: 260)
                            .opacity(0.10).accessibilityHidden(true)
                    }
                    .padding(.vertical, 18)
                VStack(spacing: 14) { step }
                    .frame(maxWidth: .infinity)
                    .animation(ui.motion, value: phase)
                Label("Same Wi-Fi  ·  Encrypted  ·  No cloud copy", systemImage: "lock")
                    .font(.footnote).foregroundStyle(ui.muted).padding(.top, 6)
            }
            .multilineTextAlignment(.center).padding(24).frame(maxWidth: 450)
            .frame(maxWidth: .infinity)
        }.scrollBounceBehavior(.basedOnSize).defaultScrollAnchor(.center, for: .alignment)
            .background(ui.paper)
    }

    @ViewBuilder private var step: some View {
        switch phase {
        case .locked, .disconnected:
            title(phase == .locked ? "0xTensor" : "Mac disconnected")
            Text(phase == .locked
                 ? "Unlock to pair or pick up a chat. Your Mac runs the model and keeps your history."
                 : "Keep your Mac awake and unlocked. Check iPhone sharing in the 0xTensor sidebar.")
                .foregroundStyle(ui.muted)
            action(phase == .locked ? "Unlock to continue" : "Reconnect", icon: "lock.open", run: unlock)
        case .unpaired:
            title("Connect your Mac")
            VStack(alignment: .leading, spacing: 14) {
                Label("Choose **Connect iPhone** in the Mac sidebar.", systemImage: "macbook")
                Label("Click **Enable sharing** to show a private code.", systemImage: "qrcode")
                Label("Scan here, then match six digits on both screens.", systemImage: "number")
            }.font(.subheadline).multilineTextAlignment(.leading)
                .padding(ui.inset).frame(maxWidth: .infinity, alignment: .leading)
                .background(ui.rail, in: .rect(cornerRadius: ui.radius))
            action(retry ? "Scan again" : "Scan Mac code", icon: "qrcode.viewfinder", run: scan)
        case .verify(let digits):
            title("Check both screens")
            LinkDigits(code: digits).padding(.vertical, 10)
            Text("If the digits match, click Codes match on your Mac. Otherwise, cancel.")
                .foregroundStyle(ui.muted)
            Button("Cancel pairing", action: cancel).frame(minHeight: 44)
        case .opening, .connecting:
            title(phase == .opening ? "Unlocking…" : recovering ? "Reconnecting…" : "Finding your Mac…")
            Button("Cancel", action: cancel).frame(minHeight: 44)
        case .online: EmptyView()
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.largeTitle.bold()).tracking(-1.1).accessibilityAddTraits(.isHeader)
    }

    private func action(_ title: String, icon: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Label(title, systemImage: icon).font(.headline).frame(maxWidth: .infinity)
                .padding(16).foregroundStyle(ui.paper).background(ui.ink, in: .rect(cornerRadius: ui.radius))
        }.buttonStyle(TouchFeedback()).padding(.top, 6)
    }
}
