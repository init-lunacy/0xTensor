import SwiftUI

/// Before validation there are no data marks. The dither opens from the center
/// into an empty plotting surface and fades at the boundary of the native card.
struct WidgetAssembly: View {
    @Environment(\.tensorTheme) private var ui
    @State private var unfolded = false
    let kind: MatrixMotif

    var body: some View {
        let open = unfolded || ui.motion.reduced
        ZStack {
            Scaffold(progress: open ? 1 : 0)
                .foregroundStyle(ui.accent)
            MatrixMark(kind, scale: .feature)
                .foregroundStyle(ui.accent)
                .scaleEffect(open ? 1 : 0.66)
        }
        .frame(maxWidth: .infinity)
        .frame(height: kind == .chart ? 180 : 82)
        .animation(ui.motion.unfold, value: kind)
        .onAppear { withAnimation(ui.motion.unfold) { unfolded = true } }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private struct Scaffold: View, Animatable {
        nonisolated var progress: Double
        nonisolated var animatableData: Double {
            get { progress }
            set { progress = newValue }
        }
        var body: some View {
            Canvas { c, size in
                guard size.width > 0, size.height > 0 else { return }
                var dots = Path()
                let dx = size.width / 2
                let dy = size.height / 2
                for column in 0..<min(160, Int(size.width / 6)) {
                    let x = CGFloat(column) * 6 + 2
                    for row in 0..<min(42, Int(size.height / 6)) {
                        let y = CGFloat(row) * 6 + 2
                        let distance = max(abs(x - dx) / dx, abs(y - dy) / dy)
                        guard distance < progress,
                            abs(x - dx) > 62 || abs(y - dy) > 31
                        else { continue }
                        let d = 0.55 + MatrixPattern.threshold(column, row)
                        dots.addEllipse(in: CGRect(x: x, y: y, width: d, height: d))
                    }
                }
                c.opacity = 0.19
                c.fill(dots, with: .foreground)
                var axes = Path()
                axes.move(to: CGPoint(x: 0, y: 0))
                axes.addLine(to: CGPoint(x: 0, y: size.height))
                axes.addLine(to: CGPoint(x: size.width, y: size.height))
                c.stroke(axes.trimmedPath(from: 0, to: progress), with: .foreground, lineWidth: 1.4)
            }
        }
    }
}
