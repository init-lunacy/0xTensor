import SwiftUI

/// Per-window geometry. Contains no user content and never invalidates a streaming transcript.
@MainActor final class ChatMotion {
    var composer: CGRect = .zero
    var scrollOffsets = [UUID: CGFloat]()
    private var lastFlight: UUID?

    func takeOrigin(for id: UUID, sent: Date, now: Date = .now) -> CGPoint? {
        guard lastFlight != id,
            (0...0.6).contains(now.timeIntervalSince(sent)), !composer.isEmpty
        else { return nil }
        lastFlight = id
        return CGPoint(x: composer.midX, y: composer.minY + 18)
    }

    func reset() {
        composer = .zero
        scrollOffsets.removeAll()
        lastFlight = nil
    }
}

extension EnvironmentValues {
    @Entry var chatMotion: ChatMotion? = nil
}

struct ComposerAnchor: ViewModifier {
    @Environment(\.chatMotion) private var space
    @Environment(\.tensorTheme) private var ui
    let empty: Bool
    @State private var offset: CGFloat = 0
    @State private var lastEmpty: Bool?
    func body(content: Content) -> some View {
        // Move the native editor, hint and controls as a unit, even as their states change.
        content.geometryGroup().offset(y: offset)
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named("chat"))
            } action: { frame in
                defer {
                    lastEmpty = empty
                    space?.composer = frame
                }
                guard let lastEmpty, lastEmpty != empty, let origin = space?.composer,
                    !origin.isEmpty, !ui.motion.reduced
                else { return }
                offset = origin.minY - frame.minY
                withAnimation(ui.motion.relocate) { offset = 0 }
            }
    }
}

struct SentQuestion: ViewModifier {
    @Environment(\.chatMotion) private var space
    @Environment(\.tensorTheme) private var ui
    let id: UUID
    let sent: Date
    let pending: Bool
    @State private var delta = CGSize.zero
    func body(content: Content) -> some View {
        content.offset(delta)
            .onGeometryChange(for: CGRect.self) { proxy in
                pending ? proxy.frame(in: .named("chat")) : .zero
            } action: { rect in
                guard !rect.isEmpty, !ui.motion.reduced,
                    let origin = space?.takeOrigin(for: id, sent: sent)
                else { return }
                MotionTrace.event("Send to transcript")
                // Limit travel for long pasted questions and scrolled conversations.
                delta = CGSize(
                    width: min(0, max(-150, origin.x - rect.midX)),
                    height: min(38, max(0, origin.y - rect.maxY)))
                withAnimation(ui.motion.relocate) { delta = .zero }
            }
    }
}

struct PaneArrival: ViewModifier {
    @Environment(\.tensorTheme) private var ui
    @State private var arrived = false
    var anchor = UnitPoint.leading
    var studio = false
    func body(content: Content) -> some View {
        let ready = arrived || ui.motion.reduced
        content.scaleEffect(ready || !studio ? 1 : 0.965, anchor: anchor)
            .offset(x: ready ? 0 : studio ? -14 : 5)
            .opacity(ready ? 1 : 0.86)
            .onAppear {
                withAnimation(studio ? ui.motion.relocate : ui.motion.reveal) { arrived = true }
            }
    }
}
