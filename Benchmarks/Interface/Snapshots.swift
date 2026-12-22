import AppKit
import CryptoKit
import SwiftUI
import Vision
@testable import MaxPlus

/// No real service, history, preferences or model files are used by these fixtures.
@main @MainActor enum Snapshots {
    static func exerciseKeys() throws {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 80),
                            styleMask: [.titled], backing: .buffered, defer: false)
        let editor = PromptEditor.Editor(frame: panel.contentView!.bounds)
        panel.contentView?.addSubview(editor)
        guard panel.makeFirstResponder(editor), panel.firstResponder === editor else {
            throw AppFailure("Composer did not accept keyboard focus")
        }
        var sent = 0, stopped = 0
        editor.submit = { sent += 1 }
        editor.stopResponse = { stopped += 1 }
        func press(_ key: UInt16, _ modifiers: NSEvent.ModifierFlags = []) {
            let chars = key == 53 ? "\u{1b}" : "\r"
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                timestamp: 1, windowNumber: panel.windowNumber, context: nil, characters: chars,
                charactersIgnoringModifiers: chars, isARepeat: false, keyCode: key)!
            editor.keyDown(with: event)
        }
        press(36, .shift)
        press(76, .option)
        press(36)
        press(76)
        press(53)
        guard editor.string.filter({ $0 == "\n" }).count == 2, sent == 2, stopped == 1 else {
            throw AppFailure("Composer shortcut behavior changed")
        }
    }

    static func main() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let output = URL(filePath: CommandLine.arguments[1])
        let scratch = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let defaults = UserDefaults(suiteName: "snapshot." + UUID().uuidString)!
        let selections = SelectionStore(url: scratch.appending(path: "Selection.json"), defaults: defaults)
        let store = Workspace(vault: Vault(folder: scratch, key: SymmetricKey(size: .bits256)), selections: selections, catalog: ModelCatalog(defaults: defaults, importsFolder: scratch.appending(path: "Models")))
        store.ready = true
        store.engine.previewReady()
        store.locked = false
        func capture(_ name: String, _ view: some View, _ width: Int, _ height: Int,
                     dark: Bool = false, contrast: Bool = false, rtl: Bool = false) async throws {
            let size = NSSize(width: width, height: height)
            let ui = InterfaceTheme(.init(motion: .reduced), reduceMotion: true, increasedContrast: contrast)
            let host = NSHostingView(rootView: view.environment(store)
                .frame(width: size.width, height: size.height).background(InterfaceTheme.canvas)
                .environment(\.tensorTheme, ui).tint(ui.accent).defaultAppStorage(defaults)
                .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
                .environment(\.colorScheme, dark ? .dark : .light)
                .environment(\.scenePhase, .active))
            let window = NSPanel(contentRect: .init(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.ignoresMouseEvents = true
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = host
            window.alphaValue = 0
            window.orderBack(nil)
            host.layoutSubtreeIfNeeded()
            defer { window.orderOut(nil) }
            try await Task.sleep(for: .milliseconds(name == "Reading" ? 1250 : 540))
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw CocoaError(.fileWriteUnknown) }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: output.appending(path: name + ".png"))
        }

        if CommandLine.arguments.contains("--continuity") {
            try await capture("Connect", Preferences(page: .phone), 710, 562)
            // Leaving a settings page revokes its invitation. Each capture owns a separate one.
            func invitation(_ code: String? = nil) -> some View {
                let preview = Workspace(vault: store.vault, selections: selections, phone: PhoneHost(defaults: defaults), catalog: store.catalog)
                preview.ready = true
                preview.locked = false
                preview.phone.previewInvitation(code: code)
                return Preferences(page: .phone).environment(preview)
            }
            try await capture("Scan", invitation(), 710, 562, dark: true)
            try await capture("Verify", invitation("042507"), 710, 562, contrast: true)
            for name in ["Scan", "Verify"] {
                let detect = VNDetectBarcodesRequest()
                detect.symbologies = [.qr]
                try VNImageRequestHandler(url: output.appending(path: name + ".png")).perform([detect])
                let codes = detect.results?.compactMap(\.payloadStringValue) ?? []
                if name == "Scan" {
                    guard codes.count == 1, PhoneGrant(invitation: codes[0]) != nil else {
                        throw AppFailure("The rendered QR did not decode as a pairing invitation.")
                    }
                } else if !codes.isEmpty { throw AppFailure("Invitation still visible during verification.") }
            }
            store.setup.previewFirstRun()
            try await capture("Start", FirstRun(), 820, 710)
            try await capture("Sidebar", Sidebar(), 192, 620, dark: true)
            return
        }
        try exerciseKeys()
        let root = scratch.appending(path: "Engine")
        for weight in [Weights.focus, .imprint] {
            let folder = weight.directory(root)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let metadata = #"{"model_type":"qwen4_moe","vision_config":{},"quantization":{"bits":4},"num_experts":128,"num_hidden_layers":40}"#
            try Data(metadata.utf8).write(to: folder.appending(path: "config.json"))
            // Sparse fixture. The inspector reads metadata only.
            let file = folder.appending(path: "sample.safetensors")
            try Data().write(to: file)
            let handle = try FileHandle(forWritingTo: file)
            try handle.truncate(atOffset: 12 << 30)
            try handle.close()
        }
        let capacity = MacCapacity(memory: 32 << 30, metal: 24 << 30, free: 120 << 30, llama: false, hot: false)
        try await capture("Library", VStack(alignment: .leading, spacing: 16) {
            Text("On this Mac").font(.title.bold())
            ForEach([Weights.focus, .imprint], id: \.self) { weight in
                LocalModelCard(source: .installed(weight), name: weight.displayName, receipt: nil,
                    mac: capacity, root: root, status: weight == .focus ? store.engineStatus : nil) { _ in
                    Button(weight == .focus ? "In use" : "Test and use") {}
                        .buttonStyle(PrimaryAction()).disabled(weight == .focus)
                }
            }
        }.padding(24), 780, 626)
        let text = """
        ## Measuring throughput
        Divide the number of generated tokens by the elapsed time. Keep the prompt and test conditions fixed.

        $$\\frac{N_{tokens}}{t_{end} - t_{start}}$$

        | Sample | Output | Time |
        | --- | ---: | ---: |
        | First | 240 tokens | 2.4 s |
        | Second | 240 tokens | 2.0 s |

        ~~~swift
        let rate = Double(tokens) / elapsed
        ~~~
        """
        var turn = Turn(question: "How do I measure generation speed?", mode: .local,
                        effort: .auto, answer: text, state: .complete)
        turn.sources = [Source(url: "https://example.org/sample", title: "Sample data", opened: true)]
        let fixed = Date(timeIntervalSinceReferenceDate: 780_000_000)
        let chat = ThreadRecord(title: "Measuring local throughput with a long title on a small Mac", updated: fixed, turns: [turn])
        store.loadHistory(Library(chats: [
            chat, ThreadRecord(title: "M4 tuning", updated: fixed.addingTimeInterval(1), pinned: true),
            ThreadRecord(title: "Research notes", updated: fixed.addingTimeInterval(2), pinned: true),
            ThreadRecord(title: "速度比較 · Génération de texte", updated: fixed.addingTimeInterval(3)),
            ThreadRecord(title: "ملخص التجربة", updated: fixed.addingTimeInterval(4), turns: [turn])
        ]))
        store.select(chat.id)
        try await capture("Reading", Home(), 1150, 820, dark: true)
        store.search = "elapsed"
        try await capture("Search", Home(), 890, 635, contrast: true)
        store.search = "ليست هنا"
        try await capture("RTL", Home(), 890, 635, rtl: true)
        let failed = PresenceActivity(id: UUID(), category: .catalog, outcome: .failed)
        let signal = PresenceSignal(state: .idle, activity: failed, engine: .ready, locked: false)
        try await capture("Recovery", PresenceCapsule(signal: signal), 350, 94)
        try await capture("Settings", Preferences(page: .display), 710, 562, dark: true)
        store.locked = true
        try await capture("Locked", Home(), 890, 635)
    }
}
