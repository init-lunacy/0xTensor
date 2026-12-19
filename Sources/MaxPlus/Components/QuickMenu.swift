import SwiftUI

struct QuickMenu: View {
    @Environment(Workspace.self) var store
    @Environment(\.openWindow) var openWindow
    private func show() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
    var body: some View {
        let state = PresenceState.read(store)
        Label(
            store.locked ? "Locked" : state == .idle ? "Engine · " + store.engine.label : state.label,
            systemImage: store.locked ? "lock.fill" : state.symbol)
        Divider()
        Button("Show 0xTensor") { show() }.keyboardShortcut("0", modifiers: .command)
        if !store.locked {
            Button("New chat") {
                store.newChat()
                show()
            }.keyboardShortcut("n", modifiers: .command)
            Button("Model Studio…") {
                show()
                store.panel = .studio
            }
            Button("Engine status…") {
                show()
                store.panel = .status
            }
            if store.busy {
                Button("Stop response") { store.stop() }.keyboardShortcut(".", modifiers: .command)
            }
            Divider()
            Button("Lock 0xTensor") { store.lock() }
        }
        Divider()
        Button("Quit 0xTensor") { NSApp.terminate(nil) }.keyboardShortcut("q", modifiers: .command)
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
