import SwiftUI

/// Same spatial order and dot field on both screens. Only active connection work owns a clock.
struct DeviceLinkMark: View {
    enum State { case idle, linking, verified }
    let state: State
    let reduced: Bool
    var size: CGFloat = 28

    var body: some View {
        HStack(spacing: size * 0.32) {
            Image(systemName: "macbook")
            if state == .linking && !reduced {
                TimelineView(.animation(minimumInterval: 1 / 18)) { tick in
                    field(phase: tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4)
                }
            } else {
                field(phase: nil)
            }
            Image(systemName: "iphone")
        }
        .font(.system(size: size, weight: .regular))
        .accessibilityHidden(true)
    }

    private func field(phase: Double?) -> some View {
        Canvas { context, bounds in
            let step = bounds.width / 23
            for column in 0..<23 {
                let x = Double(column) / 22
                let distance = phase.map { abs(x - ($0 * 1.6 - 0.3)) } ?? 1
                let pulse = max(0, 1 - 4 * distance)
                for row in -3...3 {
                    let edge = abs(Double(row)) / 3
                    let intensity = (state == .verified ? 1.0 : 0.63) - edge * 0.78 + pulse * 0.8
                    guard row == 0 || intensity > OrderedScreen.threshold(column, row) else { continue }
                    let dot = step * (0.43 + 0.3 * pulse)
                    context.opacity = min(1, max(0.16, intensity))
                    let rect = CGRect(x: (Double(column) + 0.5) * step - dot / 2,
                                      y: bounds.height / 2 + Double(row) * step - dot / 2, width: dot, height: dot)
                    context.fill(Path(ellipseIn: rect), with: .foreground)
                }
            }
        }.frame(width: size * 2.65, height: size)
    }
}

/// The comparison must be readable in the same groups on both devices, including with VoiceOver.
struct LinkDigits: View {
    let code: String

    var body: some View {
        HStack(spacing: 16) {
            Text(verbatim: String(code.prefix(3)))
            Text(verbatim: String(code.dropFirst(3)))
        }
        .font(.system(.largeTitle, design: .monospaced, weight: .medium)).tracking(2)
        .lineLimit(1).minimumScaleFactor(0.5)
        .privacySensitive().accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(code.map(String.init).joined(separator: " ")))
    }
}
