import SwiftUI

/// Small solid actions use explicit foreground pairs in both appearances.
struct PrimaryAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Face(config: configuration)
    }

    private struct Face: View {
        let config: ButtonStyle.Configuration
        @Environment(\.tensorTheme) private var ui
        @Environment(\.isEnabled) private var enabled
        @Environment(\.controlSize) private var size
        @State private var hover = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: ui.corner(.control))
            config.label.fontWeight(.medium)
                .foregroundStyle(enabled ? ui.onAccent : InterfaceTheme.muted)
                .padding(.horizontal, ui.layout.inset)
                .frame(minHeight: size == .large ? 34 : size == .small ? 24 : 28)
                .background(enabled ? ui.accent : ui.mist, in: shape)
                .overlay {
                    shape.strokeBorder(ui.onAccent.opacity(enabled && hover ? 0.36 : 0), lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
                .opacity(config.isPressed ? 0.76 : 1)
                .contentShape(Rectangle())
                .onHover { hover = $0 }
                .animation(ui.motion.touch, value: hover)
                .animation(ui.motion.touch, value: config.isPressed)
        }
    }
}

struct PrecisionSwitch: ToggleStyle {
    @Environment(\.tensorTheme) private var ui
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 10) {
                configuration.label
                Spacer(minLength: 4)
                Capsule().fill(configuration.isOn ? ui.accent : InterfaceTheme.ink.opacity(0.19))
                    .frame(width: 30, height: 17)
                    .overlay {
                        Circle().fill(configuration.isOn ? ui.onAccent : InterfaceTheme.canvas)
                            .frame(width: 13, height: 13).offset(x: configuration.isOn ? 6.5 : -6.5)
                    }
                    .overlay { SwitchGlint(position: configuration.isOn ? 1 : 0) }
                    .animation(ui.motion.feedback, value: configuration.isOn)
            }.frame(minHeight: 22).contentShape(Rectangle())
        }.buttonStyle(.plain).opacity(enabled ? 1 : ui.disabledOpacity)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
            }
    }
}

struct PrecisionMark: View {
    var size: CGFloat = 16
    var active = false
    var body: some View {
        if active {
            MatrixMark(.loading, scale: size > 20 ? .inline : .compact)
        } else {
            BloomGlyph()
                .frame(width: size, height: size).accessibilityHidden(true)
        }
    }
}
