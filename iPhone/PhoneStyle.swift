import SwiftUI

struct PhoneChoices: Codable, Equatable {
    enum Appearance: String, Codable, CaseIterable { case system, light, dark }
    enum Accent: String, Codable, CaseIterable { case graphite, iris, ocean, berry, system }
    enum Spacing: String, Codable, CaseIterable { case compact, standard, relaxed }
    enum Corners: String, Codable, CaseIterable { case crisp, precision, soft }
    enum Motion: String, Codable, CaseIterable { case system, brisk, reduced }
    enum Face: String, Codable, CaseIterable { case system, serif, rounded }
    enum Size: String, Codable, CaseIterable { case small, regular, large }
    enum Effort: String, Codable, CaseIterable {
        case auto, none, low, high, xhigh
        var title: String {
            switch self {
            case .none: "Off"
            case .xhigh: "Extra high"
            default: rawValue.capitalized
            }
        }
    }

    var appearance = Appearance.system
    var accent = Accent.graphite
    var spacing = Spacing.standard
    var corners = Corners.precision
    var motion = Motion.system
    var face = Face.system
    var size = Size.regular
    var effort = Effort.auto
    // Apple and Nano can stay local. Automatic opts in to either Nano host. A route ID pins the Mac provider.
    var speechChoice: String?
    // Optional so pre-preview settings survive the upgrade.
    private var previewRows: Bool?
    var historyPreviews: Bool {
        get { previewRows ?? false }
        set { previewRows = newValue }
    }
    var wrapCode = false
    var cards = true
    var markdown = true
    var haptics = true
    var stats = false
    var reconnect = true
    var resume = true
    var follow = true
}

@MainActor @Observable final class PhonePreferences {
    private static let key = "phone.appearance.v1"
    var values: PhoneChoices {
        didSet {
            if let bytes = try? JSONEncoder().encode(values) {
                UserDefaults.standard.set(bytes, forKey: Self.key)
            }
        }
    }
    init() {
        let bytes = UserDefaults.standard.data(forKey: Self.key) ?? Data()
        values = (try? JSONDecoder().decode(PhoneChoices.self, from: bytes)) ?? PhoneChoices()
    }
}

/// Resolve the same canvas, ink and iris values as InterfaceTheme on the Mac.
struct PhoneStyle {
    let choices: PhoneChoices
    let reduced: Bool
    var motion: Animation? { reduced ? nil : .snappy(duration: choices.motion == .brisk ? 0.15 : 0.26) }
    var inset: CGFloat { choices.spacing == .compact ? 14 : choices.spacing == .relaxed ? 23 : 18 }
    var gap: CGFloat { choices.spacing == .compact ? 7 : choices.spacing == .relaxed ? 14 : 10 }
    var radius: CGFloat { choices.corners == .crisp ? 9 : choices.corners == .soft ? 22 : 15 }
    var type: Font {
        let design: Font.Design = choices.face == .serif ? .serif : choices.face == .rounded ? .rounded : .default
        let style: Font.TextStyle = choices.size == .small ? .subheadline : choices.size == .large ? .title3 : .body
        return .system(style, design: design)
    }
    static func tone(_ day: Int, _ night: Int) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? night : day
            return UIColor(red: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
    let ink = tone(0x17181a, 0xf4f4f5)
    let muted = tone(0x646568, 0xa0a1a8)
    let paper = tone(0xffffff, 0x101112)
    let rail = tone(0xf7f7f8, 0x151617)
    let surface = tone(0xffffff, 0x1a1b1d)
    let line = Color.primary.opacity(0.125)
    var accent: Color { color(choices.accent) }
    func color(_ value: PhoneChoices.Accent) -> Color {
        switch value {
        case .graphite: ink
        case .iris: Self.tone(0x5745db, 0xa69eff)
        case .ocean: Self.tone(0x09649c, 0x6acadf)
        case .berry: Self.tone(0x98368c, 0xf999d6)
        case .system: Color(uiColor: .systemBlue)
        }
    }
}

extension EnvironmentValues {
    @Entry var phoneUI = PhoneStyle(choices: .init(), reduced: false)
}

/// No clock for settled states or reduced motion. The Mac's sampler owns all geometry.
struct ActivityInk: View {
    @Environment(\.phoneUI) private var ui
    @Environment(\.scenePhase) private var phase
    let motif: MatrixMotif
    var width: CGFloat = 56
    @State private var prior: MatrixPattern?
    @State private var changed = Date.distantPast
    private var animate: Bool { !ui.reduced && phase == .active && motif.cycles }

    var body: some View {
        Group {
            if animate {
                TimelineView(.animation(minimumInterval: 1 / 18)) { tick in
                    plate(frame(at: tick.date))
                }
            } else { plate(MatrixPattern(motif, phase: 0)) }
        }
        .frame(width: width, height: width * 13 / 25)
        .onChange(of: motif) { old, _ in
            let now = Date()
            prior = MatrixPattern(old, phase: now.timeIntervalSinceReferenceDate / 2.6)
            changed = now
        }
        .accessibilityHidden(true)
    }

    private func frame(at now: Date) -> MatrixPattern {
        var result = MatrixPattern(motif, phase: now.timeIntervalSinceReferenceDate / 2.6)
        let elapsed = now.timeIntervalSince(changed)
        if let prior, elapsed < 0.25 { result.transition(from: prior, fraction: elapsed / 0.25) }
        return result
    }

    private func plate(_ pattern: MatrixPattern) -> some View {
        Canvas { context, bounds in
            let step = bounds.width / CGFloat(MatrixPattern.width)
            for (i, level) in pattern.levels.enumerated() where level > 0 {
                let rect = CGRect(x: CGFloat(i % MatrixPattern.width) * step,
                                  y: CGFloat(i / MatrixPattern.width) * step, width: step, height: step)
                context.opacity = Double(level) / 7
                context.fill(Path(ellipseIn: rect.insetBy(dx: step * 0.1, dy: step * 0.1)), with: .color(ui.accent))
            }
        }
    }
}

struct TouchFeedback: ButtonStyle {
    @Environment(\.phoneUI) private var ui
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(!enabled ? 0.26 : configuration.isPressed ? 0.62 : 1)
            .scaleEffect(configuration.isPressed && !ui.reduced ? 0.97 : 1)
            .animation(ui.motion, value: configuration.isPressed)
    }
}

extension View {
    func phoneSurface(_ ui: PhoneStyle) -> some View {
        background(ui.surface, in: .rect(cornerRadius: ui.radius))
            .overlay { RoundedRectangle(cornerRadius: ui.radius).strokeBorder(ui.line, lineWidth: 0.7).allowsHitTesting(false) }
    }
}

/// Square optical bounds at both toolbar and caption sizes.
struct LockMark: View {
    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            context.translateBy(x: (size.width - side) / 2, y: (size.height - side) / 2)
            context.scaleBy(x: side / 20, y: side / 20)
            var shackle = Path()
            shackle.move(to: CGPoint(x: 5.5, y: 9))
            shackle.addLine(to: CGPoint(x: 5.5, y: 6))
            shackle.addArc(center: CGPoint(x: 10, y: 6), radius: 4.5,
                           startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
            shackle.addLine(to: CGPoint(x: 14.5, y: 9))
            context.stroke(shackle, with: .foreground, lineWidth: 1.9)
            var body = Path(roundedRect: CGRect(x: 1.4, y: 8, width: 17.2, height: 11), cornerRadius: 3)
            body.addRoundedRect(in: CGRect(x: 9, y: 11.5, width: 2, height: 4), cornerSize: .init(width: 1, height: 1))
            context.fill(body, with: .foreground, style: FillStyle(eoFill: true))
        }
    }
}
