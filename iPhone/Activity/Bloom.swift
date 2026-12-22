import SwiftUI

struct Bloom: View {
    let size: CGFloat
    var body: some View {
        Canvas { context, _ in
            context.translateBy(x: size / 2, y: size / 2)
            context.scaleBy(x: size / 168, y: size / 168)
            let plate = BloomPlate.at(size)
            for _ in BloomPlate.indices {
                context.fill(plate.outline, with: .foreground)
                context.rotate(by: .radians(BloomPlate.pitch))
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}


extension VoicePresence {
    var ink: Color {
        switch phase {
        case .phoneTranscription, .preparing, .phoneRendering, .phonePlayback: .mint
        case .handingBack: .orange
        case .thinking, .transcribing, .macRendering, .macPlayback: .cyan
        case .ended: .secondary
        default: .primary
        }
    }
}
