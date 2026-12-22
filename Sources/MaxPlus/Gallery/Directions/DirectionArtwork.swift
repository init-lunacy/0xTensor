#if DEBUG
    import SwiftUI

    /// One ten-petal form interpreted as a line study, an ordered halftone and a scope trace.
    /// Drawing is event driven. The idle artwork has no repeating clock.
    struct DirectionArtwork: View {
        @Environment(\.directionStyle) private var s
        @State private var phase = 0.0
        @State private var turns = 0.0
        @State private var hovered = false
        var body: some View {
            Button {
                withAnimation(s.reduced ? nil : .easeInOut(duration: 0.86)) { turns += 1 }
            } label: {
                ArtPlate(
                    style: s, phase: s.reduced ? 1 : phase,
                    turn: turns + (hovered && !s.reduced ? 0.22 : 0)
                )
                .frame(maxWidth: s.instrument ? 660 : 382)
                .frame(height: s.instrument ? 160 : 196)
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
                .onHover { value in
                    withAnimation(s.reduced ? nil : .smooth(duration: 0.56)) { hovered = value }
                }
                .onAppear {
                    withAnimation(s.reduced ? nil : .easeOut(duration: s.dither ? 0.79 : 0.55)) {
                        phase = 1
                    }
                }
                .accessibilityLabel("Rotate the \(s.direction.rawValue) study")
                .help("Click to replay the signal")
        }
    }

    private struct ArtPlate: View, Animatable {
        let style: DirectionStyle
        nonisolated var phase: Double
        nonisolated var turn: Double
        nonisolated var animatableData: AnimatablePair<Double, Double> {
            get { .init(phase, turn) }
            set {
                phase = newValue.first
                turn = newValue.second
            }
        }

        var body: some View {
            Canvas { context, size in
                context.translateBy(x: size.width / 2, y: size.height / 2)
                switch style.direction {
                case .precision: etching(&context)
                case .dither: halftone(&context)
                case .instrument: scope(&context, width: size.width)
                }
            }
        }

        private func etching(_ c: inout GraphicsContext) {
            let angle = turn * Double.pi * 0.4 + (1 - phase) * 0.54
            let count = 96
            for i in 0..<count {
                let t = Double(i) / Double(count)
                let a = t * 2 * Double.pi + angle
                let wave = cos(10 * a - angle * 7)
                let radius = (0.76 + 0.24 * phase) * (49 + 7 * wave)
                var ring = Path()
                for j in 0...70 {
                    let b = Double(j) * Double.pi / 35
                    let x = radius + (32 + 6 * sin(10 * a)) * cos(b)
                    let y = (18 + 9 * cos(10 * a)) * sin(b) + 12 * cos(b)
                    let p = CGPoint(x: x * cos(a) - y * sin(a), y: y * cos(a) + x * sin(a))
                    if j == 0 { ring.move(to: p) } else { ring.addLine(to: p) }
                }
                c.stroke(
                    ring, with: .color(style.ink.opacity(0.76 * min(1, phase * 2))), lineWidth: 0.82)
            }
            var star = Path()
            for i in 0..<5 {
                let a = Double(i) * Double.pi / 5 + angle
                let p = CGPoint(x: 7 * cos(a), y: 7 * sin(a))
                star.move(to: p)
                star.addLine(to: CGPoint(x: -p.x, y: -p.y))
            }
            c.stroke(star, with: .color(style.ink), lineWidth: 1.2)
        }

        // The threshold stays attached to the pixel grid while the lobes turn underneath.
        private func halftone(_ c: inout GraphicsContext) {
            let colors: [Color] =
                style.dark
                ? [
                    .indigo, Color(red: 0.43, green: 0.29, blue: 0.98),
                    Color(red: 0.64, green: 0.47, blue: 1),
                    Color(red: 0.73, green: 0.7, blue: 1), Color(red: 0.8, green: 0.94, blue: 1),
                ]
                : [
                    Color(red: 0.82, green: 0.75, blue: 1), Color(red: 0.6, green: 0.46, blue: 1),
                    .indigo,
                    Color(red: 0.35, green: 0.21, blue: 0.91), Color(red: 0.11, green: 0.09, blue: 0.31),
                ]
            var paths = Array(repeating: Path(), count: 5)
            let angle = turn * Double.pi * 0.4 + (1 - phase) * 0.48
            for y in -48...48 {
                for x in -78...78 {
                    let r = hypot(Double(x), Double(y))
                    let a = atan2(Double(y), Double(x)) - angle
                    let d = OrderedScreen.threshold(x, y) + 0.5 / 16
                    let twist = a + 0.011 * r
                    let lobe = 0.5 + 0.5 * cos(10 * twist)
                    let rim = 27 + 14 * sqrt(lobe)
                    let inner = 5 + 4 * pow(lobe, 3)
                    var brightness = 0.0
                    if r <= rim && r > inner {
                        let depth = (r - inner) / (rim - inner)
                        let light = cos(a + angle + 2.15)
                        brightness = 0.12 + 0.34 * lobe + 0.23 * depth + 0.15 * light
                        brightness += 0.17 * sin(10 * twist) + 0.14 * pow(depth, 8)
                    } else if r > rim {
                        brightness = 0.08 * exp(-(r - rim) / 5) * max(0, min(1, (47 - r) / 8))
                    }
                    let value = brightness * 5.2 - d - (1 - phase) * (3 + 3 * r / 44)
                    if value < 0 { continue }
                    paths[min(4, Int(value))].addRect(CGRect(x: x * 2, y: y * 2, width: 2, height: 2))
                }
            }
            for (i, path) in paths.enumerated() { c.fill(path, with: .color(colors[i])) }
        }

        private func scope(_ c: inout GraphicsContext, width: CGFloat) {
            let w = floor(width / 2) - 1
            var grid = Path()
            for x in stride(from: -w, through: w, by: 10) {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: 3))
                for y in stride(from: -72, through: 72, by: 18) {
                    grid.addRect(CGRect(x: x, y: Double(y), width: 1, height: 1))
                }
            }
            c.stroke(grid, with: .color(style.ink.opacity(0.22)), lineWidth: 0.7)
            let t = 2 * Double.pi * turn
            for k in 0...24 {
                let z = Double(k) / 24
                var trace = Path()
                for i in 0...400 {
                    let u = Double(i) / 200 - 1
                    let envelope = pow(1 - u * u, 3)
                    let amplitude = (42 + 18 * cos(u * 10 + t + z)) * envelope * phase
                    let y = amplitude * sin(u * 19 + t + z * 4 + 3 * (1 - phase)) + 15 * (z - 0.5)
                    let p = CGPoint(x: u * w, y: y)
                    if i == 0 { trace.move(to: p) } else { trace.addLine(to: p) }
                }
                c.stroke(
                    trace, with: .color(k == 24 ? style.accent : style.ink.opacity(0.18 + 0.44 * z)),
                    lineWidth: k == 24 ? 2 : 0.7)
            }
            for sign in [-1.0, 1.0] {
                var cursor = Path()
                let x = sign * w * (0.30 + 0.09 * sin(t + 0.8))
                cursor.move(to: CGPoint(x: x, y: -70))
                cursor.addLine(to: CGPoint(x: x, y: 70))
                c.stroke(
                    cursor, with: .color(style.accent), style: StrokeStyle(lineWidth: 0.8, dash: [2, 3]))
                c.fill(Path(CGRect(x: x - 2, y: -73, width: 5, height: 5)), with: .color(style.accent))
            }
        }
    }

    /// Only active work uses a timeline. Stop updating when the window is in the background.
    struct WorkSignal: View {
        @Environment(\.directionStyle) private var s
        @Environment(\.scenePhase) private var scene
        var body: some View {
            TimelineView(.animation(minimumInterval: 1 / 24, paused: s.reduced || scene == .background))
            { tick in
                let time = s.reduced ? 1 : tick.date.timeIntervalSinceReferenceDate
                Canvas { c, size in
                    let n = max(4, Int(size.width / 3))
                    let pitch = size.width / CGFloat(n)
                    for i in 0..<n {
                        let x = Double(i) * pitch
                        let a = sin(Double(i) * 0.52 - time * 5)
                        if s.dither {
                            for j in 0..<5 {
                                let d = abs(2 + 1.6 * a - Double(j))
                                let rect = CGRect(
                                    x: x, y: Double(j) * size.height / 5, width: 2, height: 2)
                                c.fill(
                                    Path(rect), with: .color(s.accent.opacity(max(0.13, 1 - d * 0.46))))
                            }
                        } else {
                            let v = s.instrument ? Double(Int(abs(a) * 4) + 1) / 5 : pow((a + 1) / 2, 3)
                            let h = max(2, size.height * v)
                            let rect = CGRect(
                                x: x, y: s.instrument ? size.height - h : (size.height - h) / 2,
                                width: s.instrument ? 2 : 1.25, height: h)
                            c.fill(Path(rect), with: .color(s.accent))
                        }
                    }
                }
            }.accessibilityHidden(true)
        }
    }

#endif
