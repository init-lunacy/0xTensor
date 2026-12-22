#if DEBUG
    import SwiftUI
    /// Development-only snapshots run entirely in memory and never call the engine.
    @MainActor enum PreviewDriver {
        static func run(_ store: Workspace) async {
            guard let path = ProcessInfo.processInfo.environment["MAXPLUS_SHOTS"] else { return }
            let dir = URL(filePath: path)
            store.ready = true
            store.engine.previewReady()
            try? await Task.sleep(for: .seconds(1))
            guard let win = NSApp.windows.first(where: { $0.title == "0xTensor" }) ?? NSApp.keyWindow
            else {
                FileHandle.standardError.write(Data("No preview window available.\n".utf8))
                NSApp.terminate(nil)
                return
            }
            func capture(_ name: String) async {
                try? await Task.sleep(for: .milliseconds(900))
                guard let view = win.contentView,
                    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
                else { return }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(
                    to: dir.appending(path: name + ".png"))
            }
            win.setContentSize(NSSize(width: 1130, height: 770))
            win.appearance = NSAppearance(named: .aqua)
            await capture("welcome")
            // A separate host lets appearance resolve before capturing native controls.
            store.draft.text = "Help me build a small Swift app"
            await capture("typing")
            store.draft.text = ""
            let root = win.contentView
            // The preview never changes the user's interactive-answer consent.
            guard let widgets = UserDefaults(suiteName: "preview." + UUID().uuidString) else {
                NSApp.terminate(nil)
                return
            }
            widgets.set(true, forKey: "interactiveAnswers")
            defer { widgets.removeObject(forKey: "interactiveAnswers") }
            let sample =
                #"{"version":1,"title":"Weekly distance","items":[{"id":"distance","type":"chart","style":"bar","unit":"km","points":[{"label":"Week 1","value":12},{"label":"Week 2","value":22},{"label":"Week 3","value":18},{"label":"Week 4","value":31}]}]}"#
            var panels: [(String, AnyView)] = [
                (
                    "building",
                    AnyView(
                        WidgetFence(code: sample, language: "max-ui", streaming: true, complete: false)
                            .defaultAppStorage(widgets)
                            .padding(22).frame(width: 620, height: 320).background(InterfaceTheme.canvas)
                    )
                ),
                (
                    "chart",
                    AnyView(
                        WidgetFence(code: sample, language: "max-ui", streaming: false)
                            .defaultAppStorage(widgets).padding(22)
                            .frame(width: 620, height: 480).background(InterfaceTheme.canvas))
                ),
                ("welcome-dark", AnyView(Home().frame(width: 1130, height: 770))),
                ("onboarding", AnyView(FirstRun().frame(width: 820, height: 710))),
                ("models", AnyView(ModelBrowser(page: .library).frame(width: 960, height: 670))),
                ("quick-menu", AnyView(QuickMenu().background(InterfaceTheme.surface))),
                ("engine", AnyView(StatusPanel())),
                ("memory", AnyView(MemoryPanel())),
            ]
            panels += SettingsPage.allCases.map { tab in
                ("settings-" + tab.rawValue, AnyView(Preferences(page: tab)))
            }
            panels.append(("appearance-dark", AnyView(Preferences(page: .display))))
            for (name, view) in panels {
                let dark = name.hasSuffix("-dark")
                let host = NSHostingView(
                    rootView: view.environment(store).applicationTheme()
                        .environment(\.colorScheme, dark ? .dark : .light))
                let panel = NSWindow(
                    contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.titled],
                    backing: .buffered, defer: false)
                panel.appearance = NSAppearance(named: name.hasSuffix("-dark") ? .darkAqua : .aqua)
                panel.contentView = host
                panel.setContentSize(host.fittingSize)
                panel.orderFront(nil)
                try? await Task.sleep(for: .milliseconds(420))
                if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(
                        to: dir.appending(path: name + ".png"))
                }
                panel.orderOut(nil)
            }
            win.contentView = root
            let fence = String(repeating: UnicodeScalar(96).description, count: 3)
            let turn = Turn(
                question: "What is a prefix cache? Show me a short example in Python.", mode: .local,
                effort: .auto,
                answer: "A **prefix cache** reuses model work from the start of an earlier prompt.\n\n"
                    + fence + "python\nfor message in messages:\n    print(message)\n" + fence
                    + "\n\nIt saves time when a long conversation has a common beginning.",
                thought: "Checking the example.", actions: ["Python · Complete"], routed: "low",
                speed: 54.3, tokens: 120, seconds: 2.3, state: .complete)
            let chat = ThreadRecord(title: "Understanding prefix caches", turns: [turn])
            store.loadHistory(
                Library(chats: [
                    chat, ThreadRecord(title: "Trip planning", pinned: true),
                    ThreadRecord(title: "A draft for the team"),
                    ThreadRecord(
                        title: "Research on local search engines",
                        updated: Date().addingTimeInterval(-86400),
                        turns: [
                            Turn(question: "Find sources for the comparison", mode: .web, effort: .auto)
                        ]),
                    ThreadRecord(
                        title: "A short story about Reykjavík",
                        updated: Date().addingTimeInterval(-250000)),
                    ThreadRecord(
                        title: "Local model notes", updated: Date().addingTimeInterval(-900000)),
                ]))
            store.selection = chat.id
            await capture("conversation")
            win.setContentSize(NSSize(width: 890, height: 635))
            win.appearance = NSAppearance(named: .darkAqua)
            store.mode = .deep
            await capture("dark")
            var typing = turn
            typing.answer = ""
            typing.state = .sending
            typing.actions = []
            typing.date = Date()
            let pending = ThreadRecord(title: "Working example", turns: [typing])
            let history = store.library
            store.loadHistory(Library(chats: [pending] + history.chats))
            store.selection = pending.id
            await capture("thinking")
            win.appearance = NSAppearance(named: .aqua)
            await capture("thinking-light")
            win.appearance = NSAppearance(named: .darkAqua)
            store.loadHistory(history)
            store.selection = nil
            store.mode = .local
            await capture("narrow")
            store.draft.text = String(repeating: "An expanded prompt in a narrow window. ", count: 32)
            await capture("expanded")
            store.draft.text = ""
            store.search = "no matches here"
            await capture("filtered")
            NSApp.terminate(nil)
        }
    }
#endif
