#if DEBUG
    import SwiftUI
    /// Development-only snapshots run entirely in memory and never call the engine.
    @MainActor enum PreviewDriver {
        static func run(_ store: Workspace) async {
            guard let path = ProcessInfo.processInfo.environment["MAXPLUS_SHOTS"] else { return }
            let dir = URL(filePath: path)
            store.ready = true
            store.engine.previewReady()
            store.lab.loadLastRun()
            if CommandLine.arguments.contains("--discover") { store.lab.options.depth = .discovery }
            if let autoRun = store.lab.recent.first(where: { $0.automatic != nil }) {
                store.lab.show(autoRun)
            }
            try? await Task.sleep(for: .seconds(1))
            guard let win = NSApp.windows.first(where: { $0.title == "0xTensor" }) ?? NSApp.keyWindow
            else { return }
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
            store.draft.text = "Help me build a small Swift app"
            await capture("typing")
            store.draft.text = ""
            if CommandLine.arguments.contains("--studio-results") {
                await store.lab.studio.refresh()
                if let latest = store.lab.studio.recent.first(where: { $0.finished }) {
                    await store.lab.studio.inspect(latest)
                }
            }
            let root = win.contentView
            if CommandLine.arguments.contains("--optimizer-bench") {
                let bench = store.lab.benchmark
                bench.start()
                while bench.active { try? await Task.sleep(for: .milliseconds(200)) }
                guard let result = bench.result else {
                    FileHandle.standardError.write(Data((bench.issue ?? "Empty benchmark").utf8))
                    NSApp.terminate(nil)
                    return
                }
                try? result.raw.write(to: dir.appending(path: "Preview.jsonl"))
            }
            var panels: [(String, AnyView)] = [
                ("optimizer", AnyView(ModelStudio(page: .benchmark))),
                ("studio", AnyView(ModelStudio(page: .model))),
                ("optimize", AnyView(ModelStudio(page: .optimize))),
                ("autopilot", AnyView(ModelStudio(page: .autopilot))),
                ("auto", AnyView(ModelStudio(page: .automatic))),
                ("search", AnyView(ModelStudio(page: .search))),
                ("weights", AnyView(ModelStudio(page: .weights))),
                ("scores", AnyView(ModelStudio(page: .results))),
            ]
            panels += SettingsPage.allCases.map { tab in
                ("settings-" + tab.rawValue, AnyView(Preferences(page: tab)))
            }
            panels.append(("appearance-dark", AnyView(Preferences(page: .display))))
            if CommandLine.arguments.contains("--discover") {
                panels = panels.filter {
                    $0.0
                        == (CommandLine.arguments.contains("--optimizer-bench")
                            ? "optimizer"
                            : (CommandLine.arguments.contains("--studio2") ? "autopilot" : "auto"))
                }
            }
            if CommandLine.arguments.contains("--research-audit") {
                do {
                    let data = try Data(contentsOf: dir.appending(path: "Proposal.json"))
                    let proposal = try ResearchProposal.parse(data)
                    let shelf = ResearchShelf(folder: dir.appending(path: "TestInbox"))
                    _ = try shelf.submit(proposal)
                    let review = ResearchController(shelf: shelf)
                    review.refresh()
                    review.open(proposal)
                    review.check(proposal)
                    while review.busy { try await Task.sleep(for: .milliseconds(100)) }
                    guard let receipt = review.checked, review.stage(in: store.lab.studio),
                        store.lab.studio.options.research == proposal,
                        store.lab.studio.options.protectedRun,
                        !store.lab.running
                    else { throw AppFailure(review.message ?? "Staging failed.") }
                    try JSONEncoder().encode(receipt).write(to: dir.appending(path: "Receipt.json"))
                    panels = [
                        (
                            "review",
                            AnyView(
                                ResearchView(desk: review, configure: {}, legacy: {}).frame(
                                    width: 526, height: 620))
                        )
                    ]
                } catch {
                    FileHandle.standardError.write(Data(error.localizedDescription.utf8))
                    NSApp.terminate(nil)
                    return
                }
            } else if CommandLine.arguments.contains("--research-inbox") {
                panels = [("inbox", AnyView(ModelStudio(page: .agents)))]
            }
            for (name, view) in panels {
                let host = NSHostingView(rootView: view.environment(store))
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
                if CommandLine.arguments.contains("--discover") {
                    NSApp.terminate(nil)
                    return
                }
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
                        title: "Studio benchmark details", updated: Date().addingTimeInterval(-900000)),
                ]))
            store.selection = chat.id
            await capture("conversation")
            win.setContentSize(NSSize(width: 890, height: 635))
            win.appearance = NSAppearance(named: .darkAqua)
            store.mode = .deep
            await capture("dark")
            store.selection = nil
            store.mode = .local
            await capture("narrow")
            store.search = "no matches here"
            await capture("filtered")
            NSApp.terminate(nil)
        }
    }
#endif
