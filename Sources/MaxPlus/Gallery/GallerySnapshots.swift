#if DEBUG
    import SwiftUI

    @MainActor enum GallerySnapshots {
        static func capture(in directory: URL) async {
            let defaultSize = CGSize(width: 1050, height: 740)
            let window = NSWindow(
                contentRect: .init(origin: .zero, size: defaultSize),
                styleMask: [.borderless], backing: .buffered, defer: false)
            window.center()
            window.orderFront(nil)
            func render(
                _ content: some View, named name: String, dark: Bool = false, frame: CGSize? = nil
            ) async throws {
                let size = frame ?? defaultSize
                window.setContentSize(size)
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                let view = NSHostingView(rootView: content.frame(width: size.width, height: size.height))
                window.contentView = view
                try await Task.sleep(for: .milliseconds(900))
                guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                view.cacheDisplay(in: view.bounds, to: rep)
                guard let data = rep.representation(using: .png, properties: [:]) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                try data.write(to: directory.appending(path: "\(name).png"), options: .atomic)
            }
            do {
                for direction in GalleryVariant.allCases {
                    let session = DirectionSession()
                    session.dark = direction == .dither
                    let size = CGSize(width: 1130, height: 760)
                    let sample = DirectionGallery(direction: direction, session: session)
                    try await render(sample, named: direction.rawValue, dark: session.dark, frame: size)
                    if direction == .bloom {
                        let dark = DirectionSession()
                        let bloom = DirectionGallery(direction: .bloom, session: dark)
                        try await render(bloom, named: "Bloom-dark", dark: true, frame: size)
                        dark.newDraft = SampleChat.question
                        try await render(bloom, named: "Bloom-draft", dark: true, frame: size)
                    }
                    session.select(session.chats.first?.id)
                    try await render(
                        sample, named: direction.rawValue + "-chat", dark: session.dark, frame: size)
                    session.page = .settings
                    try await render(
                        sample, named: direction.rawValue + "-settings", dark: session.dark, frame: size)
                    session.demo()
                    try await render(
                        sample, named: direction.rawValue + "-thinking", dark: session.dark, frame: size)
                    session.stop()
                }
                for scene in [GalleryTransitions.Scene.loading, .failure, .assembling, .done] {
                    try await render(
                        VStack(alignment: .leading, spacing: 14) { GalleryTransitions(scene: scene) }
                            .padding(26).background(Color(nsColor: .windowBackgroundColor)),
                        named: "Rehearsal-" + scene.rawValue, dark: scene != .assembling,
                        frame: CGSize(width: 780, height: 750))
                }
                try await render(InterfaceGallery(page: .identity), named: "identity-dark", dark: true)
                for page in GalleryPage.allCases {
                    try await render(
                        InterfaceGallery(page: page), named: String(describing: page),
                        dark: page == .activity || page == .responses || page == .motion)
                }
                try await render(
                    InterfaceGallery(page: .motion, choices: .init(motion: .reduced)),
                    named: "motion-reduced", frame: CGSize(width: 1000, height: 680))
                try await render(
                    InterfaceGallery(previewOutcome: .failed, page: .activity), named: "alert")
                try await render(
                    InterfaceGallery(
                        choices: .init(accent: .ocean, density: .roomy, corners: .soft, motion: .reduced)
                    ),
                    named: "custom", dark: true)
                if let defaults = UserDefaults(suiteName: "gallery." + UUID().uuidString) {
                    defaults.set(InterfaceChoices.Accent.berry.rawValue, forKey: "interface.accent")
                    defer { defaults.removeObject(forKey: "interface.accent") }
                    try await render(
                        AppearanceSettings().frame(width: 526, height: 520)
                            .background(Color(nsColor: .windowBackgroundColor))
                            .tint(InterfaceTheme(.init(accent: .berry)).accent)
                            .applicationTheme().defaultAppStorage(defaults),
                        named: "appearance", frame: CGSize(width: 526, height: 520))
                }
            } catch {
                print("Gallery snapshot failed. \(error.localizedDescription)")
            }
            window.orderOut(nil)
            NSApp.terminate(nil)
        }
    }
#endif
