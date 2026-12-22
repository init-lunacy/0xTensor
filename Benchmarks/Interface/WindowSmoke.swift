import AppKit
import CryptoKit
import SwiftUI
@testable import MaxPlus

/// Explicit foreground check of ordinary model sheets, settings and diagnostics.
@main struct WindowSmoke: App {
    @State private var store: Workspace
    init() {
        let scratch = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let defaults = UserDefaults(suiteName: "window-smoke." + UUID().uuidString)!
        let session = Workspace(vault: Vault(folder: scratch, key: SymmetricKey(size: .bits256)),
                                selections: SelectionStore(url: scratch.appending(path: "Selection.json"), defaults: defaults), catalog: ModelCatalog(defaults: defaults, importsFolder: scratch.appending(path: "Models")))
        session.ready = true
        session.locked = false
        session.engine.previewReady()
        _store = State(initialValue: session)
    }

    var body: some Scene {
        Window("Fixture", id: "test") {
            Home().environment(store).applicationTheme().overlay { Driver().environment(store) }
        }.defaultSize(width: 1040, height: 740).restorationBehavior(.disabled)
        Window("Diagnostics", id: DiagnosticsWindow.id) {
            DiagnosticsWindow().environment(store).applicationTheme()
        }.defaultLaunchBehavior(.suppressed).restorationBehavior(.disabled)
        Window("Fixture Settings", id: "fixture-settings") {
            Preferences().environment(store).applicationTheme()
        }.defaultLaunchBehavior(.suppressed).restorationBehavior(.disabled)
    }
}

private struct Driver: View {
    @Environment(\.openWindow) private var open
    @Environment(Workspace.self) private var store
    var body: some View {
        Color.clear.allowsHitTesting(false).task {
            do {
                try await verify()
                print("Model sheet reused, resized and dismissed on lock; settings and diagnostics verified.")
                NSApp.terminate(nil)
            } catch {
                FileHandle.standardError.write(Data("\(error)\n".utf8))
                exit(1)
            }
        }
    }

    private func verify() async throws {
        try await Task.sleep(for: .milliseconds(350))
        guard let window = NSApp.windows.first(where: { $0.title == "Fixture" }), window.attachedSheet == nil
        else { throw AppFailure("Unexpected automatic presentation") }
        store.panel = .models
        try await Task.sleep(for: .milliseconds(950))
        guard let sheet = window.attachedSheet else { throw AppFailure("Models failed to open") }
        window.setContentSize(.init(width: 920, height: 650))
        try await Task.sleep(for: .milliseconds(400))
        guard window.contentView!.bounds.width < 1000 else { throw AppFailure("Window failed to resize") }
        for _ in 0..<3 {
            store.panel = .models
            try await Task.sleep(for: .milliseconds(160))
            guard window.attachedSheet === sheet else { throw AppFailure("Duplicate model sheet") }
        }
        store.panel = nil
        open(id: "fixture-settings")
        try await Task.sleep(for: .milliseconds(450))
        for page in SettingsPage.allCases {
            store.settingsPage = page
            try await Task.sleep(for: .milliseconds(100))
            guard NSApp.windows.filter({ $0.title == "Fixture Settings" && $0.isVisible }).count == 1
            else { throw AppFailure("Settings navigation duplicated its window") }
        }
        open(id: DiagnosticsWindow.id)
        try await Task.sleep(for: .milliseconds(450))
        guard NSApp.windows.contains(where: { $0.title == "Diagnostics" && $0.isVisible })
        else { throw AppFailure("Diagnostics window unavailable") }
        let trace = TraceSession.shared
        let turn = Turn(question: "Fixture", mode: .local, effort: .auto)
        trace.begin(turn.id)
        try await Task.sleep(for: .milliseconds(160))
        trace.mark(.finish, turn.id)
        trace.pin()
        guard trace.baseline?.owner == turn.id else { throw AppFailure("Pin failed") }
        store.panel = .models
        try await Task.sleep(for: .milliseconds(450))
        store.lock()
        guard trace.current == nil, trace.baseline == nil else { throw AppFailure("Trace survived lock") }
        try await Task.sleep(for: .milliseconds(600))
        guard window.attachedSheet == nil else { throw AppFailure("Model sheet survived lock") }
        store.panel = .models
        try await Task.sleep(for: .milliseconds(250))
        guard window.attachedSheet == nil
        else { throw AppFailure("Locked model content became visible") }
    }
}
