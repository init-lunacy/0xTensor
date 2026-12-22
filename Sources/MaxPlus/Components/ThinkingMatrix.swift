import SwiftUI

/// Indeterminate motion. The dots share a fixed grid so only the ink changes, never the layout.
/// Phase is in cycles. Keeping it independent of response text avoids work on every token.
enum ThinkingPattern {
    enum Size {
        case inline, compact, settled

        var columns: Int {
            switch self {
            case .inline: 25
            case .compact: 13
            case .settled: 7
            }
        }
        var rows: Int { self == .inline ? 9 : 7 }
    }

    /// Two small clusters fold into a rotating rosette and separate again.
    /// A stationary core keeps the eye anchored during longer waits.
    static func sample(size: Size, phase: Double, emit: (Int, Int, Int) -> Void) {
        let t = (size == .settled ? 0 : phase - floor(phase)) * 2 * Double.pi
        let fold = (1 - cos(t)) * 0.5
        let reach = 7.7 - 5.8 * fold
        let lift = sin(t) * 1.65
        let blend = min(1, max(0, (fold - 0.5) * 2))
        let bloom = blend * blend * (3 - 2 * blend)
        let scaleX = size == .compact ? 1.75 : 1.0
        let scaleY = size == .inline ? 1.0 : 1.26
        let angle = t * 0.25
        let ca = cos(angle)
        let sa = sin(angle)
        for row in 0..<size.rows {
            let y = Double(row - size.rows / 2) * scaleY
            for column in 0..<size.columns {
                let x = Double(column - size.columns / 2) * scaleX
                let u = abs(x * ca - y * sa)
                let v = abs(x * sa + y * ca)
                let star = max(u, v) + 2.05 * min(u, v)
                let radial = x * x + y * y
                let core = max(1.4 - 0.31 * star, 1.25 - 0.23 * radial)
                var power = core
                if size != .settled {
                    let dx = abs(x) - reach
                    let dy = y - (x < 0 ? -lift : lift)
                    let satellites = 1.05 - 0.135 * (dx * dx + dy * dy)
                    // A narrow gap between the center and the eight petals keeps the
                    // three clusters legible as they meet, even on a 1x display.
                    let ring = max(0, 1.1 - abs(sqrt(radial) - 3.05) * 0.68)
                    let axis = min(min(u, v), abs(u - v) * 0.72)
                    let petals = max(0, ring - 0.48 * axis)
                    let flower = max(petals, 1.0 - radial * 0.91)
                    power = (1 - bloom) * max(core, satellites) + bloom * flower
                }
                let threshold = OrderedScreen.threshold(column, row)
                let level = Int(min(1, max(0, power)) * 7 + threshold)
                emit(column, row, level)
            }
        }
    }
}

#if os(macOS)
/// The reply, sidebar and gallery share a single renderer.
struct ThinkingMatrix: View {
    var size: ThinkingPattern.Size = .inline
    var body: some View {
        MatrixMark(
            size == .settled ? .settled : .thinking,
            scale: size == .inline ? .inline : size == .compact ? .compact : .icon)
    }
}
#endif
