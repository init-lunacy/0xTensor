import SwiftUI

struct SendButton: View {
    @Environment(\.tensorTheme) private var ui
    let busy: Bool
    let canSend: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: busy ? "stop.fill" : "arrow.up").font(
                .system(size: busy ? 11 : ui.type.action, weight: .bold)
            ).modifier(DotSwap(state: busy)).foregroundStyle(ui.choices.accent == .iris ? Color.white : ui.onAccent)
                .frame(width: ui.layout.send, height: ui.layout.send).background(
                    busy
                        ? ui.stop
                        : canSend ? ui.send : Color.secondary.opacity(0.32),
                    in: .rect(cornerRadius: ui.corner(.control))
                )

        }.disabled(!busy && !canSend).buttonStyle(SoftButton())
            .accessibilityLabel(busy ? "Stop generating" : "Send message")
            .help(busy ? "Stop generating  ⎋" : "Send  ↩︎")
    }
}

extension View {
    func composerMenu() -> some View {
        menuStyle(.borderlessButton).menuOrder(.fixed).menuIndicator(.visible).fixedSize()
    }
    func composerSurface(focused: Bool) -> some View {
        modifier(ComposerSurface(focused: focused))
    }
}

private struct ComposerSurface: ViewModifier {
    @Environment(\.tensorTheme) private var ui
    let focused: Bool
    func body(content: Content) -> some View {
        // Only the rounded plate casts a shadow. The text editor remains a live
        // AppKit view and never needs an offscreen pass as its contents change.
        let shape = RoundedRectangle(cornerRadius: ui.corner(.composer))
        let border = focused ? ui.accent.opacity(0.78)
            : InterfaceTheme.ink.opacity(ui.increasedContrast ? 0.48 : 0.18)
        content.background {
            shape.fill(InterfaceTheme.surface).tensorShadow(.composer)
        }.overlay {
            shape.stroke(border).allowsHitTesting(false)
                .animation(ui.motion.touch, value: focused)
        }
    }
}

struct NewChatButton: View {
    var selected = false
    let action: () -> Void
    var body: some View {
        RailButton(
            title: "New chat", icon: "square.and.pencil", selected: selected, hint: "⌘N", action: action)
    }
}

struct SearchRow<Content: View>: View {
    @Environment(\.tensorTheme) private var ui
    enum Style { case sidebar, library }
    let focused: Bool
    let style: Style
    @ViewBuilder let content: Content
    var body: some View {
        HStack(spacing: ui.layout.small) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            content
        }
        .textFieldStyle(.plain).font(.system(size: ui.type.detail))
        .padding(.leading, style == .sidebar ? ui.layout.inset : ui.layout.gap)
        .padding(.trailing, style == .sidebar ? ui.layout.small : ui.layout.gap)
        .padding(.vertical, style == .sidebar ? 0 : ui.layout.gap)
        .frame(height: style == .sidebar ? ui.layout.field : nil)
        .tensorSurface(
            .row, fill: InterfaceTheme.surface.opacity(style == .sidebar ? 0.42 : 1),
            border: focused ? ui.accent.opacity(0.65) : .primary.opacity(style == .sidebar ? 0.08 : 0)
        )
        .animation(ui.motion.touch, value: focused)
    }
}

struct Notice: View {
    @Environment(\.tensorTheme) private var ui
    let message: String
    @Environment(\.accessibilityReduceTransparency) private var solid
    var body: some View {
        Text(message).padding(.horizontal, ui.layout.padding).padding(.vertical, 9)
            .font(.callout).tensorSurface(.inset, fill: solid || ui.increasedContrast ? AnyShapeStyle(InterfaceTheme.surface) : AnyShapeStyle(ui.notice), border: ui.border).tensorShadow(
                .toast)
    }
}
