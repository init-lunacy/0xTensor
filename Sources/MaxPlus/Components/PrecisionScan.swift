import SwiftUI

/// Used by the gallery and by real widget assembly. Callers own the clock and accessibility.
enum PrecisionScan {
    static func draw(
        in context: inout GraphicsContext, size: CGSize, phase: Double,
        ink: Color, accent: Color
    ) {
        let width = Double(size.width)
        let height = Double(size.height)
        let cursor = width * (0.08 + 0.84 * phase)
        let count = max(1, min(120, Int(width / 4)))
        for i in 0..<count {
            let x = (Double(i) + 0.5) * width / Double(count)
            let emphasis = exp(-pow((x - cursor) / max(1, width * 0.11), 2))
            let h = 3 + (i % 10 == 0 ? 7.0 : 0) + 0.59 * height * emphasis
            let rect = CGRect(x: x, y: (height - h) / 2, width: 1, height: h)
            context.fill(Path(rect), with: .color(ink.opacity(0.24 + emphasis * 0.76)))
        }
        let marker = CGRect(x: cursor - 3, y: height * 0.07, width: 6, height: 6)
        context.fill(Path(ellipseIn: marker), with: .color(accent))
    }
}
