import AppKit
import SwiftUI

struct PresenceMark: View {
    let signal: PresenceSignal
    let size: CGFloat
    var body: some View {
        if let motif = signal.motif {
            MatrixMark(motif, scale: .compact, value: signal.progress ?? 0)
        } else {
            PrecisionMark(size: size)
        }
    }
}

struct PresenceIcon: View {
    @Environment(Workspace.self) private var store
    var body: some View {
        let signal = PresenceSignal.read(store)
        StatusBloom(signal: signal)
            .accessibilityLabel("0xTensor · " + signal.label)
            .help("0xTensor · " + signal.label)
    }
}

struct PresenceSettings: View {
    @Environment(\.tensorTheme) private var ui
    @AppStorage("topPresenceEnabled") private var enabled = false
    @AppStorage("presenceNotify.chat") private var chat = false
    @AppStorage("presenceNotify.setup") private var setup = false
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
        }.padding(ui.layout.padding)
        SettingToggle("Chat responses", "text.bubble", $chat)
        SettingToggle("Setup downloads", "arrow.down.circle", $setup)
        SettingToggle("Model downloads", "square.stack.3d.up", $catalog)
    }
}

struct PresenceObserver: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(\.colorScheme) private var scheme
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
            .onChange(of: PresenceSignal.read(store)) { _, _ in refresh() }
            .onChange(of: ui) { _, _ in refresh() }
            .onChange(of: scheme) { _, _ in refresh() }
            .onChange(of: enabled) { _, _ in refresh() }
            .onChange(of: store.locked) { _, _ in refresh() }
            .onChange(of: store.setup.event?.fraction) { _, value in
                store.presence.update(category: .setup, progress: value)
            }
            .task(id: store.presence.completion?.id) {
                guard let event = store.presence.completion else { return }
                await notifications.complete(event)
                try? await Task.sleep(for: InterfaceMotion.completionLifetime(failed: event.outcome == .failed))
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
            .onDisappear { presenter.reset() }
    }
    private func suspend() { sessionActive = false; refresh() }
    private func resume() { sessionActive = true; refresh() }
    private func refresh() {
        notifications.privacyChanged(locked: store.locked, sessionActive: sessionActive && !sleeping)
        presenter.update(
            PresenceSignal.read(store), theme: ui, scheme: scheme,
            enabled: enabled && !store.locked && sessionActive && !sleeping)
    }
}

struct PresenceCapsule: View {
    let signal: PresenceSignal
    @Environment(\.tensorTheme) private var ui
    private let size = InterfaceTheme.Layout.presence
    var body: some View {
        HStack(spacing: 8) {
            PresenceMark(signal: signal, size: 16)
                .modifier(DotSwap(state: signal.motif == .success))
            VStack(alignment: .leading, spacing: 5) {
                Text(signal.compactLabel)
                    .font(.system(size: ui.type.detail, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.82)
                    .frame(width: 156, alignment: .leading)
                if let progress = signal.progress {
                    ProgressView(value: progress).tint(.white).controlSize(.small)
                        .frame(width: 156, height: 6).accessibilityLabel("Activity progress")
                }
            }
            Spacer(minLength: 0)
            Image(systemName: signal.symbol).font(.system(size: ui.type.detail, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
        }
        .modifier(CapsuleEntrance())
        .padding(.horizontal, 17).frame(width: size.width, height: size.height)
        .foregroundStyle(.white)
        .background(.black.opacity(0.96), in: .rect(cornerRadius: ui.corner(.presence)))
        .overlay { RoundedRectangle(cornerRadius: ui.corner(.presence)).stroke(.white.opacity(0.13), lineWidth: 0.5) }
        .animation(ui.motion.presence, value: signal.label)
        .animation(ui.motion.progress, value: signal.progress)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("0xTensor · " + (signal.label))
    }
}

private struct CapsuleEntrance: ViewModifier {
    @Environment(\.tensorTheme) private var ui
    @State private var arrived = false
    func body(content: Content) -> some View {
        content.mask {
            Rectangle().scaleEffect(x: arrived || ui.motion.reduced ? 1 : 0.14)
        }.onAppear { withAnimation(ui.motion.feedback) { arrived = true } }
    }
}

/// A detached panel does not inherit the main window's SwiftUI environment.
private struct PanelRoot: View {
    let signal: PresenceSignal
    let theme: InterfaceTheme
    let scheme: ColorScheme

    var body: some View {
        PresenceCapsule(signal: signal)
            .environment(\.tensorTheme, theme)
            .environment(\.colorScheme, scheme)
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
    private var root: PanelRoot?
    private var retraction: UUID?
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
    func update(_ signal: PresenceSignal, theme: InterfaceTheme, scheme: ColorScheme, enabled: Bool) {
        let retract = enabled && sessionActive && !signal.showsPanel && !theme.motion.reduced
        root = enabled && signal.showsPanel ? PanelRoot(signal: signal, theme: theme, scheme: scheme) : nil
        if retract, let panel, panel.isVisible {
            let ticket = UUID()
            retraction = ticket
            NSAnimationContext.runAnimationGroup { context in
                context.duration = theme.motion.panelDuration
                panel.animator().alphaValue = 0
                panel.animator().setFrame(panel.frame.offsetBy(dx: 0, dy: 7), display: true)
            } completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.retraction == ticket, self.root == nil else { return }
                    self.dismiss()
                }
            }
        } else { render() }
    }
    func reset() { root = nil; dismiss() }
    private func dismiss() {
        retraction = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
    }
    private func render() {
        guard let root, sessionActive else {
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
        let width = InterfaceTheme.Layout.presence.width
        let height = InterfaceTheme.Layout.presence.height
        guard screen.visibleFrame.width >= width + 24, screen.visibleFrame.height >= height + 24 else {
            dismiss()
            return
        }
        let x = min(
            max(screen.frame.midX - width / 2, screen.visibleFrame.minX + 12),
            screen.visibleFrame.maxX - width - 12)
        panel.setFrame(
            NSRect(x: x, y: safeTop - height - 8, width: width, height: height), display: false)
        if let hosting = panel.contentView as? NSHostingView<PanelRoot> {
            hosting.rootView = root
        } else {
            panel.contentView = NSHostingView(rootView: root)
        }
        let appearing = !panel.isVisible || retraction != nil
        retraction = nil
        if appearing {
            panel.alphaValue = root.theme.motion.reduced ? 1 : 0
        }
        let destination = panel.frame
        if appearing, panel.alphaValue == 0 {
            panel.setFrame(destination.offsetBy(dx: 0, dy: 9), display: false)
        }
        panel.orderFrontRegardless()
        if appearing, panel.alphaValue == 0 {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = root.theme.motion.panelDuration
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
