import SwiftUI

/// Triggers come from command handlers and successful local copies. No global key monitor.
@MainActor @Observable final class CommandFeedback {
    private(set) var command = ""
    private(set) var ticket = 0
    func acknowledge(_ shortcut: String) {
        command = shortcut
        ticket &+= 1
    }
}

extension EnvironmentValues {
    @Entry var commandsFeedback: CommandFeedback? = nil
}

extension View {
    func shortcutPulse(_ keys: String) -> some View { modifier(ShortcutPulse(keys: keys)) }
    func copyPulse(_ ticket: Int) -> some View { modifier(CopyPulse(ticket: ticket)) }
}

private struct ShortcutPulse: ViewModifier {
    @Environment(\.commandsFeedback) private var events
    @Environment(\.tensorTheme) private var ui
    @State private var tick = 0
    let keys: String
    func body(content: Content) -> some View {
        content.overlay {
            RoundedRectangle(cornerRadius: ui.corner(.row)).strokeBorder(ui.accent, lineWidth: 1)
                .keyframeAnimator(initialValue: 0.0, trigger: tick) { mark, value in
                    mark.opacity(value)
                } keyframes: { _ in
                    MoveKeyframe(0.65)
                    CubicKeyframe(0.0, duration: ui.motion.morphDuration)
                }.allowsHitTesting(false)
        }.onChange(of: events?.ticket) {
            if events?.command == keys && !ui.motion.reduced { tick &+= 1 }
        }
    }
}

private struct CopyPulse: ViewModifier {
    @Environment(\.tensorTheme) private var ui
    let ticket: Int
    @State private var flashing = false
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if flashing && !ui.motion.reduced {
                Sweep().id(ticket).frame(height: 2).clipped().allowsHitTesting(false)
            }
        }.task(id: ticket) {
            guard ticket != 0, !ui.motion.reduced else { return }
            flashing = true
            try? await Task.sleep(for: .seconds(ui.motion.morphDuration))
            if !Task.isCancelled { flashing = false }
        }
    }

    private struct Sweep: View {
        @Environment(\.tensorTheme) private var ui
        @State private var done = false
        var body: some View {
            GeometryReader { geo in
                Capsule().fill(ui.accent.opacity(0.6))
                    .frame(width: geo.size.width * 0.28, height: 1.5)
                    .offset(x: geo.size.width * (done ? 1 : -0.28))
            }.onAppear { withAnimation(ui.motion.replyFold) { done = true } }
        }
    }
}

enum Detent {
    @MainActor static func feedback() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
    static func width(_ value: CGFloat, home: CGFloat) -> CGFloat {
        let range = InterfaceTheme.Layout.sidebarRange
        guard value.isFinite else { return home }
        if abs(value - home) <= 4 { return home }
        // Ease into the final ten points without allowing the sidebar out of bounds.
        let x = min(range.upperBound, max(range.lowerBound, value))
        let low = x - range.lowerBound
        let high = range.upperBound - x
        if low < 10 { return range.lowerBound + low * low * (20 - low) / 100 }
        if high < 10 { return range.upperBound - high * high * (20 - high) / 100 }
        return x
    }
}
