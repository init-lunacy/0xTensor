#if DEBUG
    import SwiftUI

    struct DirectionStyle: Equatable {
        var direction: ArtDirection
        var dark: Bool
        var reduced: Bool
        var instrument: Bool { direction == .instrument }
        var dither: Bool { direction == .dither }
        private func tone(_ day: Int, _ night: Int) -> Color {
            let h = dark ? night : day
            return Color(
                red: Double(h >> 16) / 255, green: Double((h >> 8) & 255) / 255,
                blue: Double(h & 255) / 255)
        }
        var ink: Color { InterfaceTheme.ink }
        var muted: Color { InterfaceTheme.muted }
        var canvas: Color {
            switch direction {
            case .precision: InterfaceTheme.canvas
            case .dither: tone(0xfcfbff, 0x100f16)
            case .instrument: tone(0xefece5, 0x1a1b19)
            }
        }
        var rail: Color {
            switch direction {
            case .precision: InterfaceTheme.rail
            case .dither: tone(0xf4f2fa, 0x17161f)
            case .instrument: tone(0xe6e3dc, 0x222320)
            }
        }
        var surface: Color {
            instrument
                ? tone(0xfbf9f3, 0x252622) : dither ? tone(0xffffff, 0x1c1b26) : InterfaceTheme.surface
        }
        var accent: Color {
            switch direction {
            case .precision: ink
            case .dither: tone(0x643ade, 0xb09aff)
            case .instrument: tone(0xb23c0c, 0xff8350)
            }
        }
        var onAccent: Color { instrument ? (dark ? .black : .white) : canvas }
        var line: Color { ink.opacity(instrument ? 0.22 : 0.105) }
        var selection: Color { dither ? accent.opacity(0.125) : ink.opacity(instrument ? 0.105 : 0.075) }
        var radius: CGFloat { instrument ? 3 : dither ? 8 : 5 }
        var row: CGFloat { instrument ? 27 : dither ? 30 : 28 }
        var width: CGFloat { instrument ? 230 : dither ? 232 : InterfaceTheme.Layout.sidebar }
        var touch: Animation? { reduced ? nil : .easeOut(duration: instrument ? 0.056 : 0.095) }
        var settle: Animation? {
            guard !reduced else { return nil }
            switch direction {
            case .precision: return .timingCurve(0.15, 0.85, 0.3, 1, duration: 0.16)
            case .dither: return .smooth(duration: 0.31)
            case .instrument: return .snappy(duration: 0.12, extraBounce: 0)
            }
        }
        func font(_ size: CGFloat = 13, _ weight: Font.Weight = .regular) -> Font {
            .system(size: size, weight: weight, design: instrument ? .monospaced : .default)
        }
        var meta: Font { .system(size: 10.5, weight: .medium, design: .monospaced) }
        var section: Font { instrument ? meta : .system(size: 11, weight: .medium) }
    }

    extension EnvironmentValues {
        @Entry var directionStyle = DirectionStyle(direction: .precision, dark: false, reduced: false)
    }

    struct LabButton: ButtonStyle {
        var solid = false
        func makeBody(configuration: Configuration) -> some View {
            Face(config: configuration, solid: solid)
        }
        private struct Face: View {
            @Environment(\.directionStyle) var s
            @Environment(\.isEnabled) var enabled
            @State private var over = false
            let config: ButtonStyle.Configuration
            let solid: Bool
            var body: some View {
                let down = enabled && config.isPressed
                config.label
                    .foregroundStyle(solid ? s.onAccent : over && enabled ? s.accent : s.ink)
                    .contentShape(Rectangle())
                    .background {
                        RoundedRectangle(cornerRadius: s.radius)
                            .fill(
                                solid
                                    ? s.accent : s.ink.opacity(down ? 0.12 : over && enabled ? 0.065 : 0)
                            )
                    }
                    .opacity(enabled ? (solid && down ? 0.74 : 1) : 0.38)
                    .offset(y: down && s.instrument && !s.reduced ? 1 : 0)
                    .onHover { over = $0 }
                    .animation(s.touch, value: over)
                    .animation(s.touch, value: down)
            }
        }
    }

    struct LabRule: View {
        @Environment(\.directionStyle) var s
        var body: some View { Rectangle().fill(s.line).frame(height: 1) }
    }

    struct LabGlyph: View {
        let symbol: String, name: String
        let action: () -> Void
        init(_ symbol: String, _ name: String, action: @escaping () -> Void) {
            self.symbol = symbol
            self.name = name
            self.action = action
        }
        var body: some View {
            Button(action: action) {
                Image(systemName: symbol).font(.system(size: 13, weight: .medium)).frame(
                    width: 27, height: 27)
            }.buttonStyle(LabButton()).help(name).accessibilityLabel(name)
        }
    }

    /// Only the newly selected marker moves. The old highlight and page leave immediately.
    struct LabRow: View {
        @Environment(\.directionStyle) var s
        let title: String
        var icon: String?
        var hint: String?
        var selected = false
        var subtitle: String?
        var showsStroke = true
        var compact = false
        enum Activity { case chat }
        var activity: Activity?
        let action: () -> Void
        var body: some View {
            Button(action: action) {
                HStack(spacing: 8) {
                    if let icon {
                        Image(systemName: icon).frame(width: 15).foregroundStyle(
                            selected ? s.accent : s.muted)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(s.font(compact ? 11 : s.instrument ? 11.5 : 13, selected ? .medium : .regular))
                            .lineLimit(1)
                        if let subtitle {
                            Text(subtitle).font(.system(size: 11)).foregroundStyle(s.muted).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    if activity == .chat && s.direction == .precision {
                        ThinkingMatrix(size: .compact)
                    } else if activity != nil {
                        WorkSignal().frame(width: 26, height: 12)
                    } else if let hint {
                        Text(hint).font(s.meta).foregroundStyle(s.muted)
                    }
                }
                .padding(.horizontal, 10).frame(height: (compact ? 29 : s.row) + (subtitle == nil ? 0 : 16))
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: s.radius).fill(s.selection)
                            .overlay(alignment: .leading) { if showsStroke { SelectionTrace() } }
                            .transition(.identity)
                    }
                }
            }.buttonStyle(LabButton()).accessibilityAddTraits(selected ? .isSelected : []).help(title)
        }
        private struct SelectionTrace: View {
            @Environment(\.directionStyle) var s
            @State private var on = false
            var body: some View {
                Group {
                    if s.dither {
                        VStack(spacing: 1) {
                            ForEach(0..<6, id: \.self) { i in
                                Rectangle().frame(width: 3, height: 2)
                                    .opacity(on || s.reduced ? 1 : 0.08)
                                    .animation(
                                        s.reduced
                                            ? nil
                                            : .linear(duration: 0.055).delay(
                                                Double((i * 5) % 6) * 0.023), value: on)
                            }
                        }
                    } else {
                        Rectangle().frame(width: s.instrument ? 4 : 2, height: s.instrument ? 19 : 14)
                            .scaleEffect(y: on || s.reduced ? 1 : 0.1)
                            .animation(s.touch, value: on)
                    }
                }.foregroundStyle(s.accent).onAppear { on = true }
            }
        }
    }

#endif
