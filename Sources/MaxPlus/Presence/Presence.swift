import AppKit
import SwiftUI

/// This state deliberately contains no prompt, response, transcript, filename or model path.
enum PresenceState: String, Equatable {
    case idle, starting, generating, listening, speaking, voice, optimizing, attention
    var label: String {
        switch self {
        case .idle: "Ready"
        case .starting: "Waking up"
        case .generating: "Thinking"
        case .listening: "Listening"
        case .speaking: "Speaking"
        case .voice: "Voice ready"
        case .optimizing: "Optimizing"
        case .attention: "Engine needs attention"
        }
    }
    var symbol: String {
        switch self {
        case .idle: "sparkle"
        case .starting: "circle.dotted"
        case .generating: "ellipsis"
        case .listening: "mic.fill"
        case .speaking: "waveform"
        case .voice: "headphones"
        case .optimizing: "slider.horizontal.3"
        case .attention: "exclamationmark.circle"
        }
    }
    var animates: Bool { self != .idle && self != .attention && self != .voice }
    @MainActor static func read(_ store: Workspace) -> Self {
        guard !store.locked else { return .idle }
        if store.voice.listening { return .listening }
        if store.voice.speaking { return .speaking }
        if store.lab.running { return .optimizing }
        if store.engine.loading || store.engine.stats?.weights.restoring == true { return .starting }
        if store.busy { return .generating }
        if store.voice.active { return .voice }
        if case .failed = store.engine.phase { return .attention }
        return .idle
    }
}

struct PresenceIcon: View {
    @Environment(Workspace.self) private var store
    var body: some View {
        let state = PresenceState.read(store)
        let activity = store.presence.current
        let label = store.locked ? "Locked" : activity?.label ?? state.label
        Image(systemName: store.locked ? "lock.fill" : activity?.symbol ?? (state == .idle ? "sparkles" : state.symbol))
            .accessibilityLabel("0xTensor · " + label)
            .help("0xTensor · " + label)
    }
}

struct PresenceSettings: View {
    @AppStorage("topPresenceEnabled") private var enabled = false
    @AppStorage("presenceNotify.chat") private var chat = false
    @AppStorage("presenceNotify.setup") private var setup = false
    @AppStorage("presenceNotify.tune") private var tune = false
    @AppStorage("presenceNotify.catalog") private var catalog = false
    @State private var permissionMessage: String?
    var body: some View {
        SettingToggle("Show activity at the top of the display", "macbook", $enabled)
        SettingDivider()
        VStack(alignment: .leading, spacing: 10) {
            Text("Background completion alerts").font(.headline)
            Text("Optional, quiet alerts when you’re in another app. No chat text, filenames or model paths. Alerts are suppressed while locked.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Allow macOS notifications…") {
                Task { permissionMessage = await PresenceNotifications.requestAuthorization() }
            }
            if let permissionMessage {
                Text(permissionMessage).font(.caption).foregroundStyle(.secondary)
            }
        }.padding(14)
        SettingToggle("Chat responses", "text.bubble", $chat)
        SettingToggle("Setup downloads", "arrow.down.circle", $setup)
        SettingToggle("Optimization runs", "slider.horizontal.3", $tune)
        SettingToggle("Model downloads", "square.stack.3d.up", $catalog)
    }
}

struct PresenceObserver: View {
    @Environment(Workspace.self) private var store
    @Environment(\.openWindow) private var openWindow
    @AppStorage("topPresenceEnabled") private var enabled = false
    @State private var presenter = PresencePresenter()
    @State private var notifications = PresenceNotifications()
    @State private var sessionActive = true
    @State private var sleeping = false
    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onAppear {
                notifications.connect {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                refresh()
            }
            .onChange(of: PresenceState.read(store), initial: true) { _, _ in refresh() }
            .onChange(of: store.presence.current) { _, _ in refresh() }
            .onChange(of: enabled) { _, _ in refresh() }
            .onChange(of: store.locked) { _, _ in refresh() }
            .onChange(of: store.setup.event?.fraction) { _, value in
                store.presence.update(category: .setup, progress: value)
            }
            .onChange(of: store.lab.progress) { _, value in
                store.presence.update(category: .tune, progress: value)
            }
            .task(id: store.presence.completion?.id) {
                guard let event = store.presence.completion else { return }
                await notifications.complete(event)
                try? await Task.sleep(for: .seconds(event.outcome == .failed ? 5 : 2.4))
                guard !Task.isCancelled else { return }
                store.presence.clearCompletion(id: event.id)
            }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(
                for: NSWorkspace.sessionDidResignActiveNotification)) { _ in suspend() }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(
                for: NSWorkspace.willSleepNotification)) { _ in sleeping = true; refresh() }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(
                for: NSWorkspace.sessionDidBecomeActiveNotification)) { _ in resume() }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(
                for: NSWorkspace.didWakeNotification)) { _ in
                    sleeping = false
                    // Waking is separate from session activation; it cannot undo a lock.
                    refresh()
                }
            .onDisappear { presenter.dismiss() }
    }
    private func suspend() { sessionActive = false; refresh() }
    private func resume() { sessionActive = true; refresh() }
    private func refresh() {
        notifications.privacyChanged(locked: store.locked, sessionActive: sessionActive && !sleeping)
        presenter.update(
            PresenceState.read(store), activity: store.presence.current,
            enabled: enabled && !store.locked && sessionActive && !sleeping)
    }
}

private struct PresenceCapsule: View {
    let state: PresenceState
    var activity: PresenceActivity?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing: 10) {
            Bloom(size: 34, active: activity.map { $0.outcome == nil } ?? state.animates)
            VStack(alignment: .leading, spacing: 5) {
                Text(activity?.label ?? state.label)
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                if let progress = activity?.progress, activity?.outcome == nil {
                    ProgressView(value: progress).tint(Color.iris)
                        .frame(width: 148).accessibilityLabel("Activity progress")
                }
            }
            Spacer(minLength: 6)
            Image(systemName: activity?.symbol ?? state.symbol).font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
        }
        .padding(.horizontal, 17).frame(width: 292, height: 58)
        .foregroundStyle(.white)
        .background(.black.opacity(0.96), in: .rect(cornerRadius: 23))
        .overlay { RoundedRectangle(cornerRadius: 23).stroke(.white.opacity(0.13), lineWidth: 0.5) }
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: state)
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: activity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("0xTensor · " + (activity?.label ?? state.label))
    }
}

/// Nonactivating, click-through, read-only public AppKit surface; never becomes key.
@MainActor private final class PresencePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor @Observable private final class PresencePresenter {
    @ObservationIgnored private var panel: PresencePanel?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []
    private var state = PresenceState.idle
    private var activity: PresenceActivity?
    private var enabled = false
    private var sessionActive = true

    init() {
        let center = NotificationCenter.default
        for notification in [
            NSApplication.didChangeScreenParametersNotification,
            NSWindow.didChangeScreenNotification, NSWindow.didBecomeMainNotification,
        ] {
            observers.append(
                center.addObserver(forName: notification, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor in self?.render() }
                })
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for notification in [
            NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.willSleepNotification,
        ] {
            workspaceObservers.append(
                workspace.addObserver(forName: notification, object: nil, queue: .main) {
                    [weak self] _ in
                    Task { @MainActor in
                        self?.sessionActive = false
                        self?.dismiss()
                    }
                })
        }
        for notification in [
            NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.didWakeNotification,
        ] {
            workspaceObservers.append(
                workspace.addObserver(forName: notification, object: nil, queue: .main) {
                    [weak self] _ in
                    Task { @MainActor in
                        self?.sessionActive = true
                        self?.render()
                    }
                })
        }
    }
    isolated deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }
    func update(_ state: PresenceState, activity: PresenceActivity?, enabled: Bool) {
        self.state = state
        self.activity = activity
        self.enabled = enabled
        render()
    }
    func dismiss() {
        panel?.orderOut(nil)
        panel?.contentView = nil
    }
    private func render() {
        guard enabled, sessionActive, activity?.outcome != .cancelled,
            activity != nil || (state != .idle && state != .voice) else {
            dismiss()
            return
        }
        guard let screen = NSApp.mainWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first else {
            dismiss()
            return
        }
        let panel = panel ?? makePanel()
        self.panel = panel
        // Keep all content below both the camera housing and the native menu bar.
        let safeTop = min(screen.visibleFrame.maxY, screen.frame.maxY - screen.safeAreaInsets.top)
        let width: CGFloat = 292
        let height: CGFloat = 58
        guard screen.visibleFrame.width >= width + 24, screen.visibleFrame.height >= height + 24 else {
            dismiss()
            return
        }
        let x = min(
            max(screen.frame.midX - width / 2, screen.visibleFrame.minX + 12),
            screen.visibleFrame.maxX - width - 12)
        panel.setFrame(
            NSRect(x: x, y: safeTop - height - 8, width: width, height: height), display: false)
        if let hosting = panel.contentView as? NSHostingView<PresenceCapsule> {
            hosting.rootView = PresenceCapsule(state: state, activity: activity)
        } else {
            panel.contentView = NSHostingView(rootView: PresenceCapsule(state: state, activity: activity))
        }
        let appearing = !panel.isVisible
        if appearing {
            panel.alphaValue = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : 0
        }
        let destination = panel.frame
        if appearing, panel.alphaValue == 0 {
            panel.setFrame(destination.offsetBy(dx: 0, dy: 9), display: false)
        }
        panel.orderFrontRegardless()
        if appearing, panel.alphaValue == 0 {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.28
                panel.animator().setFrame(destination, display: true)
                panel.animator().alphaValue = 1
            }
        }
    }
    private func makePanel() -> PresencePanel {
        let panel = PresencePanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.sharingType = .none
        panel.isExcludedFromWindowsMenu = true
        panel.title = "0xTensor activity"
        return panel
    }
}
