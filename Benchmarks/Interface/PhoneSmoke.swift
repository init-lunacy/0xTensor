import AppKit
import CryptoKit
import SwiftUI
@testable import MaxPlus

/// Standalone fixture host for the simulator. No access to the user's history or Keychain.
@main @MainActor enum PhoneSmoke {
    static func main() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let file = URL(filePath: CommandLine.arguments[1])
        let output = URL(filePath: CommandLine.arguments[2])
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = UserDefaults(suiteName: "phone-smoke." + UUID().uuidString)!
        let store = Workspace(vault: Vault(folder: folder, key: SymmetricKey(size: .bits256)),
                              selections: SelectionStore(url: folder.appending(path: "Selection.json"), defaults: defaults), catalog: ModelCatalog(defaults: defaults, importsFolder: folder.appending(path: "Models")))
        try Listener.verify(at: store.engine.root)
        try await Listener.confirm()
        let stats = try await EngineStats.read()
        guard stats.active_requests?.isEmpty == true, stats.memory_pressure != "critical",
              !["critical","serious"].contains(stats.thermal_state) else { throw AppFailure("Busy Mac") }
        _ = try await store.vault.load()
        store.engine.previewReady()
        store.ready = true
        store.locked = false
        let chat = ThreadRecord(title: "Planning the weekend", turns: [
            Turn(question: "How many people are coming?", mode: .local, effort: .auto,
                 answer: "We have two groups, one with 18 people and another with 24.", state: .complete)])
        store.loadHistory(Library(chats: [chat, ThreadRecord(title: "Swift concurrency"),
                                          ThreadRecord(title: "Notes on the night sky")]))
        store.selection = chat.id
        store.draft.text = "keep on Mac"
        let dashboard = NSHostingView(rootView: DiagnosticsWindow().environment(store).applicationTheme())
        let conversation = NSHostingView(rootView: Home().environment(store).applicationTheme())
        func present(_ view: NSView, _ width: CGFloat) -> NSPanel {
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: 680),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.contentView = view
            panel.ignoresMouseEvents = true
            panel.center()
            view.layoutSubtreeIfNeeded()
            return panel
        }
        let panels = [present(conversation, 960), present(dashboard, 1040)]
        defer { for panel in panels { panel.orderOut(nil) } }
        TraceSession.shared.attach()
        let render = Task { @MainActor in
            while !Task.isCancelled {
                conversation.layoutSubtreeIfNeeded()
                dashboard.layoutSubtreeIfNeeded()
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
        defer { render.cancel() }
        if CommandLine.arguments.contains("--live-probe") {
            guard CPUVoice.available, NanoProvider.installed else { throw AppFailure("Missing local voice assets") }
        }
        let key = PhoneGrant()
        store.phone.fixture(store, grant: key)
        defer { store.phone.pause(); try? FileManager.default.removeItem(at: file) }
        for _ in 0..<100 where !store.phone.available { try await Task.sleep(for: .milliseconds(40)) }
        guard let port = store.phone.fixturePort else { throw AppFailure("No fixture listener") }
        try Data((key.invitation + " " + String(port.rawValue)).utf8).write(to: file, options: .withoutOverwriting)
        for _ in 0..<500 where !store.busy { try await Task.sleep(for: .milliseconds(100)) }
        guard store.busy else { throw AppFailure("Phone did not send a request") }
        for _ in 0..<900 where store.busy { try await Task.sleep(for: .milliseconds(100)) }
        if CommandLine.arguments.contains("--live-probe") {
            for _ in 0..<300 where store.live.active { try await Task.sleep(for: .milliseconds(100)) }
            guard !store.live.active, store.current?.turns.last?.answer.contains("42") == true,
                  store.draft.text == "keep on Mac" else { throw AppFailure("Live turn or draft failed") }
            await store.flush()
            return
        }
        await store.flush()
        try await Task.sleep(for: .seconds(2))
        for _ in 0..<70 where store.phoneOffer == nil { try await Task.sleep(for: .milliseconds(100)) }
        guard store.phoneOffer == chat.id, store.current?.id == chat.id, store.current?.turns.count == 2,
              let turn = store.current?.turns.last, turn.state == .complete, turn.answer.contains("42"),
              store.draft.text == "keep on Mac", let trace = TraceSession.shared.current,
              trace.owner == turn.id, trace.marks[.first] != nil, trace.marks[.layout] != nil,
              trace.marks[.finish] != nil else { throw AppFailure("Reply, layout or draft check failed") }
        let reopened = try await store.vault.load()
        guard reopened.chats.first?.turns.last?.id == turn.id else { throw AppFailure("Missing encrypted reply") }
        let bitmap = dashboard.bitmapImageRepForCachingDisplay(in: dashboard.bounds)!
        dashboard.cacheDisplay(in: dashboard.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: output.appending(path: "Diagnostics.png"))
        let timings = Dictionary(uniqueKeysWithValues: trace.marks.map { ($0.key.rawValue, $0.value) })
        try JSONEncoder().encode(timings).write(to: output.appending(path: "send.json"))
        print("Mac inference, encrypted round trip, timeline, draft and vault verified")
        try await Task.sleep(for: .seconds(8))
        store.lock()
        try await Task.sleep(for: .seconds(3))
    }
}
