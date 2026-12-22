import SwiftUI

struct QuickMenu: View {
    @Environment(Workspace.self) var store
    @Environment(\.openWindow) var openWindow
    @Environment(\.openSettings) private var settings
    @State private var unloading = false
    @State private var unloadIssue: String?
    private func show() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
    private var canUnload: Bool {
        store.engine.owns && store.engine.online && store.canChangeEngine
            && !store.phone.connected && !unloading
    }
    var body: some View {
        let signal = PresenceSignal.read(store)
        let status = store.engineStatus
        VStack(alignment: .leading, spacing: 16) {
            PresenceHeader(signal: signal, open: show)
            if !store.locked {
                EngineMetrics(status: status, signal: signal)
                HStack {
                    Button("New chat", systemImage: "square.and.pencil") {
                        store.newChat()
                        show()
                    }
                    .disabled(!store.acceptsCommands)
                    Button("Models", systemImage: "square.stack.3d.up") {
                        store.panel = .models
                        show()
                        NSApp.activate(ignoringOtherApps: true)
                    }
                }.buttonStyle(.bordered)
                HStack {
                    Button(store.phone.stage.label, systemImage: store.phone.stage.icon) {
                        store.settingsPage = .phone
                        NSApp.activate(ignoringOtherApps: true)
                        settings()
                    }
                    Spacer()
                    if store.phone.listening {
                        Button("Pause") { store.phone.pauseByUser() }
                    }
                }
                if store.busy {
                    Button("Stop response", systemImage: "stop.fill") { store.stop() }
                        .keyboardShortcut(".", modifiers: .command)
                }
                if store.catalog.downloading {
                    Button("Pause download", systemImage: "pause.fill") { store.catalog.pause() }
                } else if store.setup.running {
                    Button("Pause setup", systemImage: "pause.fill") { store.setup.cancel() }
                }
                HStack {
                    Button(unloading ? "Unloading…" : "Unload model", systemImage: "eject") {
                        let started = store.engine.started
                        unloading = true
                        unloadIssue = nil
                        Task {
                            do {
                                guard !store.phone.connected else { throw AppFailure("Phone connected.") }
                                try await store.disconnectEngine(started: started)
                            } catch {
                                unloadIssue = "Engine is in use. Finish active work and try again."
                            }
                            unloading = false
                        }
                    }.disabled(!canUnload)
                    Spacer()
                    Button("Engine status") {
                        store.panel = .status
                        show()
                    }
                }.font(.caption)
                if let unloadIssue { Text(unloadIssue).font(.caption).foregroundStyle(.secondary) }
                if store.engine.online && !store.engine.owns {
                    Text("An external engine is managed by its launcher.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("Open 0xTensor to unlock your workspace.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Open 0xTensor") { show() }.buttonStyle(PrimaryAction())
            }
            Divider()
            HStack {
                if !store.locked {
                    Button("Lock", systemImage: "lock") { store.lock() }
                    SettingsLink { Image(systemName: "gearshape") }
                        .help("Settings").accessibilityLabel("Settings")
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q", modifiers: .command)
            }.font(.caption)
        }.padding(18).frame(width: InterfaceTheme.Layout.quickMenuWidth)
    }
}

struct EngineMetrics: View {
    @Environment(\.tensorTheme) private var ui
    let status: EngineStatus
    let signal: PresenceSignal

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(status.model)
                .font(.system(size: ui.type.control, weight: .semibold)).lineLimit(2)
            metric("Engine", value: status.state.label)
            metric("Provider", value: status.provider)
            if let stats = status.stats {
                if let memory = status.memory { metric("Memory", value: memory) }
                if let context = status.context { metric("Context", value: context) }
                if let speed = status.decode {
                    metric("Decode rate", value: speed)
                }
                metric("Thermal", value: stats.thermal_state.capitalized)
                metric("Memory pressure", value: stats.memory_pressure.capitalized)
            } else {
                Text("Live metrics appear when the engine connects.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let progress = signal.progress {
                ProgressView(value: progress).tint(ui.accent)
            }
        }.padding(ui.layout.padding).background(
            .quaternary.opacity(0.5), in: .rect(cornerRadius: ui.corner(.card)))
    }
    private func metric(_ title: String, value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit().lineLimit(1)
        }.font(.caption)
    }
}

struct PresenceHeader: View {
    @Environment(\.tensorTheme) private var ui
    let signal: PresenceSignal
    let open: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            PresenceMark(signal: signal, size: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text("0xTensor").font(.system(size: ui.type.icon, weight: .semibold))
                Group {
                    if signal.ready { Text(signal.label) }
                    else { Label(signal.label, systemImage: signal.symbol) }
                }.font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: open) { Image(systemName: "arrow.up.forward.app") }
                .help("Open 0xTensor").accessibilityLabel("Open 0xTensor")
        }
    }
}
