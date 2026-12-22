import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var workspace: Workspace?
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let workspace else { return .terminateNow }
        workspace.beginClosing()
        workspace.live.close()
        workspace.phone.pause()
        workspace.catalog.pause()
        workspace.setup.cancel()
        workspace.voice.transcription.cancel()
        workspace.voice.stop()
        workspace.stop()
        workspace.engine.stop()
        // Save tasks execute off the main actor. AppKit may suspend main-actor tasks during termination.
        workspace.pendingSaves.wait()
        return .terminateNow
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { sender.windows.first { $0.title == "0xTensor" }?.makeKeyAndOrderFront(nil) }
        return true
    }
}
@main enum ApplicationEntry {
    @MainActor static func main() {
        #if DEBUG
        if let script = Rehearsal.script { Rehearsal.main(script); return }
        if CommandLine.arguments.contains("--gallery")
            || Bundle.main.object(forInfoDictionaryKey: "TensorGalleryOnly") as? Bool == true {
            GalleryApp.main()
            return
        }
        #endif
        MaxPlusApp.main()
    }
}

struct MaxPlusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = Workspace()
    @State private var commandFeedback = CommandFeedback()
    @AppStorage("appearance") private var appearance = "System"
    @AppStorage("sidebar") private var sidebar = true
    @AppStorage("menuBar") private var menuBar = false
    init() {
        UserDefaults.standard.register(defaults: [
            "showStats": true, "memory": true, "recall": false, "sidebar": true, "fontSize": 15.0,
        ])
    }
    var body: some Scene {
        Window("0xTensor", id: "main") {
            Group {
                if store.engine.standalone && !store.locked {
                    if store.setup.offline { ModelBrowser(page: .library) }
                    else { FirstRun() }
                } else {
                    Home().environment(\.commandsFeedback, commandFeedback)
                }
            }.background { PresenceObserver() }.environment(store).applicationTheme()
                .preferredColorScheme(scheme)
                .task(id: store.engine.standalone) {
                    delegate.workspace = store
                    #if DEBUG
                    if CommandLine.arguments.contains("--experience-preview") {
                        await ExperiencePreview.run(store)
                        return
                    }
                    #endif
                    store.updates.attach(to: store)
                    guard !store.engine.standalone else { return }
                    #if DEBUG
                        if CommandLine.arguments.contains("--check-installation") {
                            await InstallationCheck.run(store)
                            return
                        }
                        if CommandLine.arguments.contains("--preview") {
                            await PreviewDriver.run(store)
                            return
                        }
                    #endif
                    await store.start()
                    store.phone.resume(store)
                }
                .onChange(of: store.readyForModel && store.engine.owns && !store.busy) { _, idle in
                    guard idle, !store.voice.active, !store.live.active,
                          store.voice.dictationLimit(pressure: store.engine.stats?.memory_pressure,
                                                     thermal: store.engine.stats?.thermal_state) == nil else { return }
                    store.voice.transcription.prepareNano()
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in
                    store.live.close()
                    store.phone.pause()
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidWakeNotification)) { _ in
                    store.phone.resume(store)
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
                    store.phone.resume(store)
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidBecomeActiveNotification)) { _ in
                    store.phone.resume(store)
                }
                .onReceive(DistributedNotificationCenter.default().publisher(for: .init("com.apple.screenIsUnlocked"))) { _ in
                    store.phone.resume(store)
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in
                    store.live.close()
                    store.phone.pause()
                    store.checkpointResponse()
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidResignActiveNotification)) { _ in
                    store.live.close()
                    store.phone.pause()
                }
                .onReceive(DistributedNotificationCenter.default().publisher(for: .init("com.apple.screenIsLocked"))) { _ in
                    store.live.close()
                    store.phone.pause()
                }
                .onReceive(
                    NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
                ) { _ in
                    if UserDefaults.standard.bool(forKey: "autoLock"), store.ready, !store.locked {
                        store.lock()
                    }
                }
        }.windowStyle(.hiddenTitleBar).defaultSize(width: 1130, height: 770)
            .commands {
                CommandGroup(after: .appInfo) {
                    Button("Check for Updates…") {
                        Task {
                            await store.updates.check()
                            if store.updates.available != nil && !store.updates.busy {
                                store.updates.review()
                            } else {
                                let alert = NSAlert()
                                alert.messageText = store.updates.message ?? "Finish active work before updating."
                                alert.runModal()
                            }
                        }
                    }.disabled(store.updates.checking)
                }
                if !store.engine.standalone {
                    CommandGroup(replacing: .newItem) {
                        Button("Models…") { commandFeedback.acknowledge("⌥⌘L"); store.panel = .models }.keyboardShortcut("l", modifiers: [.command, .option]).disabled(!store.acceptsCommands)
                        Button("New Chat") { commandFeedback.acknowledge("⌘N"); store.newChat() }.keyboardShortcut("n").disabled(!store.acceptsCommands)
                        Button("Attach Files…") { commandFeedback.acknowledge("⌘O"); store.pick() }.keyboardShortcut("o").disabled(!store.acceptsCommands || store.busy || !store.engine.profile.allowsMedia)
                        Button("Export Chat…") { if let c = store.current { store.export(c) } }
                            .keyboardShortcut("e", modifiers: [.command, .shift]).disabled(
                                !store.acceptsCommands || store.current == nil)
                    }
                    CommandMenu("Chat") {
                        Button("Toggle Sidebar") { sidebar.toggle() }.keyboardShortcut(
                            "s", modifiers: [.command, .control])
                        Button("Search Chats") {
                            sidebar = true
                            commandFeedback.acknowledge("⌘K")
                            store.focusSearch = true
                        }.keyboardShortcut("k").disabled(!store.acceptsCommands)
                        Button("Focus Composer") { commandFeedback.acknowledge("⌘L"); store.focusTicket += 1 }.keyboardShortcut("l").disabled(!store.acceptsCommands)
                        Divider()
                        Button("Stop Response") { store.stop() }.keyboardShortcut(.escape, modifiers: [])
                            .disabled(!store.busy || store.panel != nil || store.preview != nil || store.link != nil || store.locked)
                        Button("Temporary Chat") { commandFeedback.acknowledge("⇧⌘N"); store.requestTemporary() }.keyboardShortcut(
                            "n", modifiers: [.command, .shift]
                        ).disabled(store.busy || !store.acceptsCommands)
                        Button("Memory…") { commandFeedback.acknowledge("⇧⌘M"); store.panel = .memory }.keyboardShortcut(
                            "m", modifiers: [.command, .shift]
                        ).disabled(!store.acceptsCommands)
                        Button("Engine Status…") { commandFeedback.acknowledge("⌥⌘I"); store.panel = .status }.keyboardShortcut(
                            "i", modifiers: [.command, .option]
                        ).disabled(store.locked)
                        Divider()
                        Button("Open Web App") { store.engine.openWeb() }.disabled(
                            !store.engine.online || store.locked)
                        Button("Lock 0xTensor") { store.lock() }.keyboardShortcut(
                            "l", modifiers: [.command, .shift])
                    }
                }
            }
        #if DEBUG
        Window("Diagnostics", id: DiagnosticsWindow.id) {
            DiagnosticsWindow().environment(store).applicationTheme().preferredColorScheme(scheme)
        }.defaultSize(width: 1040, height: 710).defaultLaunchBehavior(.suppressed)
            .restorationBehavior(.disabled)
        Window("Interface Gallery", id: "interface-gallery") {
            DirectionGallery()
        }.defaultSize(width: 1130, height: 760).defaultLaunchBehavior(.suppressed)
        #endif
        MenuBarExtra(isInserted: store.engine.standalone ? .constant(false) : $menuBar) {
            QuickMenu().environment(store).applicationTheme().preferredColorScheme(scheme)
        } label: {
            PresenceIcon().environment(store).applicationTheme()
        }.menuBarExtraStyle(.window)
        Settings {
            if store.engine.standalone {
                Text("Finish setup in the 0xTensor window to configure chat and tools.").padding(28)
            } else {
                Preferences().environment(store).applicationTheme().preferredColorScheme(scheme)
            }
        }
    }
    private var scheme: ColorScheme? {
        appearance == "Dark" ? .dark : appearance == "Light" ? .light : nil
    }
}
