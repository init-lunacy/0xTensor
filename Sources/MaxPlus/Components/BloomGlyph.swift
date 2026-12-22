import SwiftUI

/// The same impression in one ink. At working sizes the gutters carry the fold.
struct BloomGlyph: View, Animatable {
    nonisolated var fill: Double = 1
    var sweep: Double?
    nonisolated var animatableData: Double {
        get { fill }
        set { fill = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let diameter = min(size.width, size.height)
            let scale = diameter / (2 * BloomPlate.radius)
            let outline = BloomPlate.at(diameter).outline
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            for i in BloomPlate.indices {
                let amount = sweep.map { BloomPlate.sweep(i, phase: $0) }
                    ?? MatrixPattern.ease(2 * fill - Double(i) / Double(BloomPlate.count))
                var petal = context
                petal.rotate(by: .radians(BloomPlate.angle(i)))
                petal.opacity = BloomPlate.opacity(amount)
                petal.fill(outline, with: .foreground)
            }
        }
    }
}
