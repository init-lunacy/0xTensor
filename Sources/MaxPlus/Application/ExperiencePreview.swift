#if DEBUG
    import SwiftUI

    /// A separate development process captures only fixture data and public discovery results.
    @MainActor enum ExperiencePreview {
        static func run(_ store: Workspace) async {
            guard let path = ProcessInfo.processInfo.environment["TENSOR_SHOTS"] else { return }
            let dir = URL(filePath: path)
            let panel = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 960, height: 700),
                styleMask: [.borderless], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.center()
            panel.appearance = NSAppearance(named: .aqua)
            func shoot(
                _ view: some View, name: String, delay: Int = 1400, width: CGFloat = 960,
                height: CGFloat = 700
            ) async {
                let content = NSHostingView(
                    rootView: view.environment(store).frame(width: width, height: height)
                        .background(Color(nsColor: .windowBackgroundColor)))
                panel.setContentSize(.init(width: width, height: height))
                panel.contentView = content
                panel.orderFront(nil)
                try? await Task.sleep(for: .milliseconds(delay))
                if let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
                    content.cacheDisplay(in: content.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(
                        to: dir.appending(path: name + ".png"))
                }
            }
            await shoot(FirstRun(), name: "setup")
            await shoot(ModelBrowser(), name: "models", delay: 6500)
            var turn = Turn(
                question: "Chart the weekly distance for my last four runs.", mode: .local, effort: .auto
            )
            turn.thought = "Reviewing the supplied distances."
            turn.actions = ["Checking units"]
            turn.answer = """
                You logged your longest run in week four.

                ```max-ui
                {"version":1,"title":"Weekly distance","items":[{"id":"distance","type":"chart","style":"line","unit":"km","points":[{"label":"Week 1","value":12},{"label":"Week 2","value":22},{"label":"Week 3","value":18},{"label":"Week 4","value":31}]}]}
                """
            turn.firstText = 4.2
            await shoot(Exchange(turn: turn, last: true).padding(38), name: "building")
            turn.answer += "\n```"
            turn.state = .complete
            await shoot(Exchange(turn: turn, last: true).padding(38), name: "chart")
            panel.appearance = NSAppearance(named: .darkAqua)
            await shoot(QuickMenu(), name: "menu", width: 380, height: 460)
            panel.orderOut(nil)
            NSApp.terminate(nil)
        }
    }
#endif
