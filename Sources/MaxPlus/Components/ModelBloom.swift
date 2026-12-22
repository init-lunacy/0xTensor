import SwiftUI

/// A field of halftone petals used only in model identity surfaces.
struct PetalField: View {
    let ink: Color
    var body: some View {
        Canvas { context, size in
            let plate = BloomPlate.display
            let side = min(size.width, size.height)
            guard side > 0 else { return }
            let step: CGFloat = min(side / 28, side > 110 ? 3.5 : 2.8)
            for y in stride(from: CGFloat(0), to: size.height, by: step) {
                for x in stride(from: CGFloat(0), to: size.width, by: step) {
                    let dx = (x - size.width / 2) * 168 / side
                    let dy = (y - size.height / 2) * 168 / side
                    let angle = atan2(dx, -dy)
                    let length = hypot(dx, dy)
                    let low = Int(floor(angle / BloomPlate.pitch))
                    let inside = [low, low + 1].contains { i in
                        let local = angle - Double(i) * BloomPlate.pitch
                        return plate.outline.contains(CGPoint(x: length * sin(local), y: -length * cos(local)))
                    }
                    guard inside else { continue }
                    let threshold = OrderedScreen.threshold(Int(x / step), Int(y / step))
                    let alpha = min(1, (0.5 + threshold * 0.45) * (1.35 - length / 160))
                    let dot = step * (0.47 + 0.4 * threshold)
                    context.opacity = alpha
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: dot, height: dot)), with: .color(ink))
                }
            }
        }.drawingGroup().allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Keep the print static. Only the light passing over it moves during verification.
struct ModelBloom: View {
    let switching: Bool
    let confirmation: Int
    let ink: Color
    let reduced: Bool
    let motion: Animation?
    @Environment(\.scenePhase) private var phase
    var body: some View {
        PetalField(ink: ink)
            .mask {
                if switching && !reduced && phase == .active {
                    TimelineView(.animation(minimumInterval: 1 / 24)) { tick in
                        let cycle = tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
                        AngularGradient(colors: [.black, .black.opacity(0.62), .black.opacity(0.15), .black],
                                        center: .center, angle: .degrees(cycle * 360))
                    }
                } else { Color.black }
            }
            .scaleEffect(switching && !reduced ? 0.89 : 1)
            .animation(motion, value: switching)
            .keyframeAnimator(initialValue: 1.0, trigger: confirmation) { view, value in
                view.scaleEffect(reduced ? 1 : value)
            } keyframes: { _ in
                CubicKeyframe(1.06, duration: reduced ? 0 : 0.16)
                CubicKeyframe(1, duration: reduced ? 0 : 0.26)
            }
    }
}
