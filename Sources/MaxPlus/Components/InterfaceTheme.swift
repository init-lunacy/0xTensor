import SwiftUI

/// Persist only user decisions. A scene can resolve a different set without writing defaults.
struct InterfaceChoices: Equatable, Sendable {
    enum Accent: String, CaseIterable {
        case graphite = "Graphite"
        case iris = "Iris"
        case system = "System"
        case ocean = "Ocean"
        case berry = "Berry"
    }
    enum Density: String, CaseIterable {
        case compact = "Compact"
        case standard = "Standard"
        case roomy = "Roomy"
    }
    enum Corners: String, CaseIterable {
        case precision = "Precision"
        case crisp = "Crisp"
        case original = "Original"
        case soft = "Soft"
    }
    enum Motion: String, CaseIterable {
        case automatic = "Follow Mac"
        case brisk = "Brisk"
        case reduced = "Reduced"
    }

    var accent = Accent.graphite
    var density = Density.standard
    var corners = Corners.precision
    var motion = Motion.automatic
}

struct InterfaceTheme: Equatable, Sendable {
    let choices: InterfaceChoices
    let motion: InterfaceMotion
    let increasedContrast: Bool
    init(_ choices: InterfaceChoices = .init(), reduceMotion: Bool = false, increasedContrast: Bool = false) {
        self.increasedContrast = increasedContrast
        self.choices = choices
        motion = InterfaceMotion(choice: choices.motion, systemReduced: reduceMotion)
    }

    /// Resolve colors at display time, including in detached panels and sheets.
    private static func tone(_ day: Int, _ night: Int) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let h = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? night : day
                return NSColor(
                    srgbRed: CGFloat(h >> 16) / 255, green: CGFloat((h >> 8) & 255) / 255,
                    blue: CGFloat(h & 255) / 255, alpha: 1)
            })
    }
    static let ink = tone(0x17181a, 0xf4f4f5)
    static let canvas = tone(0xffffff, 0x101112)
    static let rail = tone(0xf7f7f8, 0x151617)
    static let surface = tone(0xffffff, 0x1a1b1d)
    static let muted = tone(0x646568, 0xa0a1a8)
    private static let iris = tone(0x5745db, 0xa69eff)
    private static let ocean = tone(0x09649c, 0x6acadf)
    private static let berry = tone(0x98368c, 0xf999d6)
    var selection: Color { accent.opacity(increasedContrast ? 0.19 : (choices.accent == .graphite ? 0.085 : 0.12)) }
    var onAccent: Color { choices.accent == .system ? Self.systemInk : Self.canvas }
    // Resolve the user's actual macOS tint, which can be yellow, graphite or a custom control color.
    private static let systemInk = Color(nsColor: NSColor(name: nil) { appearance in
        var foreground = NSColor.white
        appearance.performAsCurrentDrawingAppearance {
            guard let rgb = NSColor.controlAccentColor.usingColorSpace(.sRGB) else { return }
            func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            let luminance = 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent)
                + 0.0722 * linear(rgb.blueComponent)
            if luminance > 0.179 { foreground = .black }
        }
        return foreground
    })
    var accent: Color {
        switch choices.accent {
        case .graphite: Self.ink
        case .iris: Self.iris
        case .system: Color(nsColor: .controlAccentColor)
        case .ocean: Self.ocean
        case .berry: Self.berry
        }
    }
    var send: Color { choices.accent == .iris ? .indigo : accent }
    var stop: Color { choices.accent == .iris ? Color(nsColor: .systemIndigo) : accent }
    var mist: Color { .primary.opacity(0.048) }
    var cardFill: Color { Self.surface }
    var border: Color { Self.ink.opacity(increasedContrast ? 0.38 : 0.125) }
    var hover: Color { .primary.opacity(increasedContrast ? 0.13 : 0.065) }
    var pressed: Color { .primary.opacity(0.11) }
    var disabledOpacity: Double { 0.4 }
    var panel: Material { .regular }
    var notice: Material { .thick }
    var dropTarget: Material { .ultraThin }
    var type: Typography { Typography() }
    var layout: Layout { Layout(density: choices.density) }

    enum Corner: CGFloat, CaseIterable {
        case detail = 6
        case thumbnail = 7
        case control = 9
        case row = 10
        case tile = 11
        case inset = 12
        case card = 14
        case library = 15
        case surface = 16
        case bubble = 18
        case setup = 20
        case composer = 22
        case presence = 23
    }
    func corner(_ role: Corner) -> CGFloat {
        let radius: CGFloat =
            switch role {
            case .detail: 3
            case .thumbnail: 4
            case .control, .row, .tile: 5
            case .inset, .presence: 6
            case .card, .library, .surface: 8
            case .composer, .setup: 10
            case .bubble: 11
            }
        switch choices.corners {
        case .precision: return radius
        case .original: return role.rawValue
        case .crisp: return max(2, (radius * 0.6).rounded())
        case .soft: return (role.rawValue * 1.22).rounded()
        }
    }
    struct Typography {
        let micro: CGFloat = 10, shortcut: CGFloat = 11, detail: CGFloat = 12
        let control: CGFloat = 13, symbol: CGFloat = 13, icon: CGFloat = 13, input: CGFloat = 15
        let action: CGFloat = 15, heading: CGFloat = 19, title: CGFloat = 22
        let brand: CGFloat = 27, onboarding: CGFloat = 25, metric: CGFloat = 32, welcome: CGFloat = 28
        var modelTitle: Font { .system(size: heading, weight: .semibold) }
        var controlTitle: Font { .system(size: control, weight: .semibold) }
        var annotation: Font { .system(size: detail, weight: .medium) }
        var metricLabel: Font { .system(size: 10.5, weight: .medium, design: .monospaced) }
    }
    struct Layout {
        let density: InterfaceChoices.Density
        private var offset: CGFloat {
            switch density {
            case .compact: -2
            case .standard: 0
            case .roomy: 3
            }
        }
        var tight: CGFloat { 6 + offset / 2 }
        var small: CGFloat { 8 + offset / 2 }
        var gap: CGFloat { 8 + offset }
        var inset: CGFloat { 10 + offset }
        var padding: CGFloat { 12 + offset }
        var section: CGFloat { 14 + offset }
        var group: CGFloat { 18 + offset }
        var railRow: CGFloat { 28 + offset * 2 }
        var utilityRow: CGFloat { max(22, railRow - 3) }
        var toggle: CGFloat { 30 + offset }
        var field: CGFloat { 28 + offset }
        var newChat: CGFloat { 28 + offset }
        var icon: CGFloat { 27 + offset }
        var send: CGFloat { 29 + offset }
        var menu: CGFloat { 26 + offset }
        static let columnWidth: CGFloat = 680
        static let sidebar: CGFloat = 222
        static let sidebarRange: ClosedRange<CGFloat> = 192...296
        static let presence = CGSize(width: 282, height: 46)
        static let quickMenuWidth: CGFloat = 340
    }
}

extension EnvironmentValues {
    @Entry var tensorTheme = InterfaceTheme()
}

extension View {
    func tensorSurface<S: ShapeStyle>(_ role: InterfaceTheme.Corner, fill: S, border: Color = .clear)
        -> some View
    {
        modifier(TensorSurface(role: role, fill: fill, border: border))
    }
    func tensorShadow(_ role: InterfaceShadow) -> some View {
        modifier(role)
    }
}

private struct TensorSurface<S: ShapeStyle>: ViewModifier {
    @Environment(\.tensorTheme) private var ui
    let role: InterfaceTheme.Corner
    let fill: S
    let border: Color

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: ui.corner(role))
        content.background(fill, in: shape).overlay { shape.stroke(border).allowsHitTesting(false) }
    }
}

enum InterfaceShadow: ViewModifier {
    case composer, toast, floating
    @ViewBuilder func body(content: Content) -> some View {
        ShadowContent(role: self, content: content)
    }
    private struct ShadowContent: View {
        let role: InterfaceShadow
        let content: InterfaceShadow.Content
        @Environment(\.colorScheme) private var scheme
        @Environment(\.motionBudget) private var budget
        var body: some View {
            switch role {
            case .composer:
                if budget.generating || budget.constrained {
                    content
                } else {
                    content.shadow(color: .black.opacity(scheme == .light ? 0.045 : 0.14), radius: 14, y: 3)
                }
            case .toast:
                content.shadow(color: .black.opacity(scheme == .dark ? 0.28 : 0.10), radius: 10, y: 4)
            case .floating:
                content.shadow(color: .black.opacity(scheme == .dark ? 0.24 : 0.08), radius: 6, y: 2)
            }
        }
    }
}
