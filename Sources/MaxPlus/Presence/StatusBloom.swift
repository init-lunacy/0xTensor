import SwiftUI

/// MenuBarExtra consumes an image label. Reuse a small set of template plates so macOS
/// supplies the correct foreground in every menu-bar appearance.
struct StatusBloom: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(\.accessibilityReduceMotion) private var systemReduced
    @State private var step = 0
    let signal: PresenceSignal

    var body: some View {
        let cycling = signal.animates && signal.progress == nil && !ui.motion.reduced && !systemReduced
        Group {
            if signal.animates {
                let frame = signal.progress.map { Int(MatrixPattern.unit($0) * Double(BloomPlate.count)) }
                let mark = frame.map { Self.progress[$0] } ?? Self.frames[cycling ? step : 0]
                Image(nsImage: mark).renderingMode(.template)
            } else if signal.ready {
                Image(nsImage: Self.progress[BloomPlate.count]).renderingMode(.template)
            } else {
                Image(systemName: signal.symbol)
            }
        }
        .task(id: cycling) {
            guard cycling else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(ui.motion.menuInterval)) } catch { return }
                let position = ui.motion.thinkingPhase(at: .now) * Double(Self.frameCount)
                step = Int(position.rounded()) % Self.frameCount
            }
        }
    }

    private static let frameCount = 3 * BloomPlate.count
    private static let frames = (0..<frameCount).map { plate(phase: Double($0) / Double(frameCount)) }
    private static let progress = (0...BloomPlate.count).map { plate(filled: $0) }

    private static func plate(phase: Double = 0, filled: Int? = nil) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let scale = 8.5 / BloomPlate.radius
            context.saveGState()
            defer { context.restoreGState() }
            context.translateBy(x: 9, y: 9)
            context.scaleBy(x: scale, y: scale)
            context.setFillColor(NSColor.black.cgColor)
            for i in BloomPlate.indices {
                let amount = filled.map { i < $0 ? 1.0 : 0 } ?? BloomPlate.sweep(i, phase: phase)
                context.setAlpha(BloomPlate.opacity(amount))
                context.addPath(BloomPlate.micro.outline.cgPath)
                context.fillPath()
                context.rotate(by: BloomPlate.pitch)
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
