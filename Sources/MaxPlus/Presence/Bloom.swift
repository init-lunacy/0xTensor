import SwiftUI

/// The original ten-petal artwork, with each petal hinged independently around its root.
struct Bloom: View {
    var size: CGFloat = 62
    var active = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var started: Date?
    @State private var settling: Date?
    private let hues: [UInt32] = [
        0x7362ff, 0x4945ed, 0x285ffe, 0x21bce5, 0x4585fd,
        0x7042ed, 0xbc55f3, 0xee68d5, 0xaf5dfb, 0x856aff,
    ]
    var body: some View {
        let animate = active && !reduceMotion && scenePhase != .background
        TimelineView(.animation(minimumInterval: 1 / 30, paused: started == nil || reduceMotion)) {
            timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let gain = amplitude(at: timeline.date)
            ZStack {
                ForEach(0..<10) { index in
                    let phase = time * 1.25 + Double(index) * .pi / 5
                    let color = Color(rgb: hues[index])
                    let lift = gain * 0.28 * sin(phase)
                    let turn = Double(index) * .pi / 5 + gain * 0.046 * cos(phase)
                    let petal = Petal(lift: lift, turn: turn)
                    petal
                        .fill(
                            LinearGradient(
                                colors: [
                                    color.mix(with: Color(rgb: 0x3d16be), by: 0.55), color,
                                    color.mix(with: .white, by: 0.25 + lift * 0.35),
                                ],
                                startPoint: .center,
                                endPoint: UnitPoint(x: 0.5 - 0.5 * sin(turn), y: 0.5 - 0.5 * cos(turn)))
                        )
                        .overlay { petal.stroke(.white.opacity(0.34), lineWidth: size / 256) }
                }
                Image(systemName: "plus")
                    .font(.system(size: size * 0.19, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color(rgb: 0x7960fc))
            }
            .frame(width: size, height: size)
        }
        .accessibilityHidden(true)
        .task(id: animate) {
            if animate {
                started = Date()
                settling = nil
            } else if started != nil {
                settling = Date()
                if !reduceMotion { try? await Task.sleep(for: .milliseconds(370)) }
                guard !Task.isCancelled else { return }
                started = nil
                settling = nil
            }
        }
    }

    private func amplitude(at date: Date) -> Double {
        guard let started, !reduceMotion else { return 0 }
        func ease(_ elapsed: Double) -> Double {
            let x = min(1, max(0, elapsed / 0.35))
            return x * x * (3 - 2 * x)
        }
        let rise = ease(date.timeIntervalSince(started))
        let decay = settling.map { 1 - ease(date.timeIntervalSince($0)) } ?? 1
        return rise * decay
    }
}

private struct Petal: Shape {
    let lift: Double
    let turn: Double
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            // Hinge at the base, then rotate around the bloom axis and project into the view.
            let dy = y - 118
            let radius = 118 + dy * cos(lift)
            let z = dy * sin(lift)
            let scale = 1 / (1024 - z * 0.8)
            return CGPoint(
                x: rect.midX + (x * cos(turn) - radius * sin(turn)) * scale * rect.width,
                y: rect.midY - (x * sin(turn) + radius * cos(turn)) * scale * rect.height)
        }
        var path = Path()
        path.move(to: point(20, 118))
        path.addCurve(to: point(98, 468), control1: point(155, 188), control2: point(240, 384))
        path.addCurve(to: point(-95, 320), control1: point(10, 525), control2: point(-119, 425))
        path.addCurve(to: point(20, 118), control1: point(-73, 242), control2: point(8, 193))
        path.closeSubpath()
        return path
    }
}

extension Color {
    fileprivate init(rgb: UInt32) {
        self.init(
            .sRGB, red: Double((rgb >> 16) & 255) / 255,
            green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}
