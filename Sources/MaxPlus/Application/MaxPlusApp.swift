import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var workspace: Workspace?
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let workspace else { return .terminateNow }
        workspace.catalog.pause()
        workspace.setup.cancel()
        workspace.voice.stop()
        workspace.lab.shutdown()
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
@main struct MaxPlusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = Workspace()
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
                if store.engine.standalone {
                    if store.setup.offline { ModelStudio(page: .benchmark) }
                    else { FirstRun() }
                } else {
                    Home()
                }
            }.background { PresenceObserver() }.environment(store)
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
                            await LabCheck.checkInstallation(store)
                            return
                        }
                        if CommandLine.arguments.contains("--verify-auto") {
                            await AutoCheck.run(store)
                            return
                        }
                        if CommandLine.arguments.contains("--exercise-lab") {
                            await LabCheck.run(store)
                            return
                        }
                        if CommandLine.arguments.contains("--preview") {
                            await PreviewDriver.run(store)
                            return
                        }
                    #endif
                    await store.start()
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in
                    store.checkpointResponse()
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
                        Button("Models…") { store.panel = .models }.keyboardShortcut("l", modifiers: [.command, .option]).disabled(store.locked || !store.ready)
                        Button("New Chat") { store.newChat() }.keyboardShortcut("n").disabled(store.locked)
                        Button("Attach Files…") { store.pick() }.keyboardShortcut("o").disabled(store.locked)
                        Button("Export Chat…") { if let c = store.current { store.export(c) } }
                            .keyboardShortcut("e", modifiers: [.command, .shift]).disabled(
                                store.locked || store.current == nil)
                    }
                    CommandMenu("Chat") {
                        Button("Toggle Sidebar") { sidebar.toggle() }.keyboardShortcut(
                            "s", modifiers: [.command, .control])
                        Button("Search Chats") {
                            sidebar = true
                            store.focusSearch = true
                        }.keyboardShortcut("k")
                        Button("Focus Composer") { store.focusTicket += 1 }.keyboardShortcut("l")
                        Divider()
                        Button("Stop Response") { store.stop() }.keyboardShortcut(.escape, modifiers: [])
                            .disabled(!store.busy)
                        Button("Temporary Chat") { store.requestTemporary() }.keyboardShortcut(
                            "n", modifiers: [.command, .shift]
                        ).disabled(store.busy || store.locked)
                        Button("Model Studio…") { store.panel = .studio }.keyboardShortcut(
                            "m", modifiers: [.command, .option]
                        ).disabled(store.locked || !store.ready)
                        Button("Memory…") { store.panel = .memory }.keyboardShortcut(
                            "m", modifiers: [.command, .shift]
                        ).disabled(store.locked || !store.ready)
                        Button("Engine Status…") { store.panel = .status }.keyboardShortcut(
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
        MenuBarExtra(isInserted: store.engine.standalone ? .constant(false) : $menuBar) {
            QuickMenu().environment(store)
        } label: {
            PresenceIcon().environment(store)
        }.menuBarExtraStyle(.window)
        Settings {
            if store.engine.standalone {
                Text("Finish setup in the 0xTensor window to configure chat and tools.").padding(28)
            } else {
                Preferences().environment(store).preferredColorScheme(scheme)
            }
        }
    }
    private var scheme: ColorScheme? {
        appearance == "Dark" ? .dark : appearance == "Light" ? .light : nil
    }
}
