import SwiftUI

struct QuickMenu: View {
    @Environment(Workspace.self) var store
    @Environment(\.openWindow) var openWindow
    @State private var unloading = false
    @State private var unloadIssue: String?
    private func show() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
    private var canUnload: Bool {
        store.engine.owns && store.engine.online && !store.busy && !store.lab.running
            && !store.voice.active && !unloading && !store.importing && !store.setup.running
    }
    var body: some View {
        let state = PresenceState.read(store)
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Bloom(size: 38, active: !store.locked && state.animates)
                VStack(alignment: .leading, spacing: 3) {
                    Text("0xTensor").font(.system(size: 15, weight: .semibold))
                    Label(store.locked ? "Locked" : store.presence.current?.label ?? (state == .idle ? store.engine.label : state.label),
                          systemImage: store.locked ? "lock.fill" : state.symbol)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { show() } label: { Image(systemName: "arrow.up.forward.app") }
                    .help("Open 0xTensor").accessibilityLabel("Open 0xTensor")
            }
            if !store.locked {
                VStack(alignment: .leading, spacing: 10) {
                    Text(store.engine.profile.weights.displayName)
                        .font(.system(size: 13, weight: .semibold)).lineLimit(2)
                    metric("Engine", value: store.engine.label)
                    if let stats = store.engine.stats {
                        metric("Memory", value: String(format: "%.1f GB", stats.memory_actual.current_bytes / 1_000_000_000))
                        metric("Context", value: stats.maximum_context_tokens.formatted() + " tokens")
                        if let speed = stats.metrics.decode_tokens_per_second {
                            metric("Last decode", value: String(format: "%.1f tok/s", speed))
                        }
                        metric("Thermal", value: stats.thermal_state.capitalized)
                        metric("Memory pressure", value: stats.memory_pressure.capitalized)
                    } else {
                        Text("Live metrics appear when the engine connects.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let progress = store.presence.current?.progress,
                        store.presence.current?.outcome == nil {
                        ProgressView(value: progress).tint(Color.iris)
                    }
                }.padding(14).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 14))
                HStack {
                    Button("New chat", systemImage: "square.and.pencil") { store.newChat(); show() }
                        .disabled(store.busy)
                    Button("Model Studio", systemImage: "square.stack.3d.up") {
                        store.panel = .studio; show()
                    }
                }.buttonStyle(.bordered)
                if store.busy {
                    Button("Stop response", systemImage: "stop.fill") { store.stop() }
                        .keyboardShortcut(".", modifiers: .command)
                }
                if store.lab.running {
                    Button("Stop optimization", systemImage: "stop.fill") { store.lab.cancel() }
                }
                if store.catalog.downloading {
                    Button("Pause download", systemImage: "pause.fill") { store.catalog.pause() }
                } else if store.setup.running {
                    Button("Pause setup", systemImage: "pause.fill") { store.setup.cancel() }
                }
                HStack {
                    Button(unloading ? "Unloading…" : "Unload model", systemImage: "eject") {
                        unloading = true
                        unloadIssue = nil
                        Task {
                            do { try await store.engine.drain() }
                            catch { unloadIssue = "Engine is in use. Finish active work and try again." }
                            unloading = false
                        }
                    }.disabled(!canUnload)
                    Spacer()
                    Button("Engine status") { store.panel = .status; show() }
                }.font(.caption)
                if let unloadIssue { Text(unloadIssue).font(.caption).foregroundStyle(.secondary) }
                if store.engine.online && !store.engine.owns {
                    Text("An external engine is managed by its launcher.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("Open 0xTensor to unlock your workspace.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Open 0xTensor") { show() }.buttonStyle(.borderedProminent)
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
        }.padding(18).frame(width: 340)
    }
    private func metric(_ title: String, value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit().lineLimit(1)
        }.font(.caption)
    }
}

extension Engine {
    var diagnostics: String {
        var lines = [
            "0xTensor " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") + " • macOS " + ProcessInfo.processInfo.operatingSystemVersionString,
            "Profile: " + profile.key, "Engine: " + label,
            "Launch: " + (owns ? "managed" : "external or stopped"),
        ]
        if let stats {
            lines.append(
                "Context: \(stats.maximum_context_tokens) • Thermal: \(stats.thermal_state) • Memory pressure: \(stats.memory_pressure)"
            )
            lines.append(
                String(
                    format: "Memory: %.2f GiB • Peak: %.2f GiB",
                    stats.memory_actual.current_bytes / 1_073_741_824,
                    stats.memory_actual.peak_bytes / 1_073_741_824))
            if let speed = stats.metrics.decode_tokens_per_second {
                lines.append(String(format: "Session rate: %.2f tok/s", speed))
            }
        }
        return (lines + activity).joined(separator: "\n")
    }
}
