import SwiftUI

/// Compact grids are event-driven. Drawing a completed run needs no animation clock.
struct ProbeGrid: View, Animatable {
    @Environment(\.tensorTheme) private var ui
    let total: Int
    var answers: [Bool] = []
    nonisolated var filled: Double
    nonisolated var animatableData: Double {
        get { filled }
        set { filled = newValue }
    }

    var body: some View {
        Canvas { c, size in
            guard total > 0 else { return }
            let columns = min(total, max(1, Int(size.width / 6)))
            let rows = (total + columns - 1) / columns
            let pitch = min(10, size.width / CGFloat(columns), size.height / CGFloat(rows))
            let side = pitch * 0.64
            for i in 0..<total {
                let x = CGFloat(i % columns) * pitch
                let y = (size.height - CGFloat(rows) * pitch) / 2 + CGFloat(i / columns) * pitch
                let rect = CGRect(x: x, y: y, width: side, height: side)
                let intensity = MatrixPattern.unit(filled - Double(i))
                if answers.indices.contains(i) && !answers[i] {
                    c.stroke(Path(ellipseIn: rect), with: .color(.orange), lineWidth: 1.1)
                } else {
                    c.fill(
                        Path(ellipseIn: rect), with: .color(ui.accent.opacity(0.16 + 0.84 * intensity)))
                }
            }
        }.frame(height: total > 60 ? 34 : 16)
            .animation(ui.motion.feedback, value: filled)
            .accessibilityHidden(true)
    }
}

struct MeasurementStrip: View {
    @Environment(\.tensorTheme) private var ui
    let data: MeasurementActivity
    var body: some View {
        HStack(spacing: 18) {
            if !data.candidates.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    let kept = data.candidates.filter { data.retained?.contains($0) ?? true }
                    Text(data.retained == nil ? "\(kept.count) screened" : "\(kept.count) advanced")
                    GeometryReader { geo in
                        let columns = max(1, min(24, Int(geo.size.width / 6)))
                        let rows = max(1, (kept.count + columns - 1) / columns)
                        let pitch = min(
                            9, geo.size.width / CGFloat(columns), geo.size.height / CGFloat(rows))
                        ForEach(Array(kept.enumerated()), id: \.element) { index, id in
                            Circle().fill(
                                ui.accent.opacity(data.active == id || data.best == id ? 1 : 0.58)
                            )
                            .frame(width: pitch * 0.64, height: pitch * 0.64)
                            .position(
                                x: geo.size.width / 2 + pitch
                                    * (CGFloat(index % columns) - CGFloat(min(kept.count, columns) - 1)
                                        / 2),
                                y: geo.size.height / 2 + pitch
                                    * (CGFloat(index / columns) - CGFloat(rows - 1) / 2)
                            )
                            .transition(
                                ui.motion.reduced
                                    ? .identity : .scale(scale: 0.1).combined(with: .opacity))
                        }
                    }.frame(height: 32).animation(ui.motion.bloom, value: kept)
                }.frame(width: 140)
            }
            if data.count > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(data.answers.count) / \(data.count) checks")
                        Spacer()
                        Text("\(data.answers.filter { !$0 }.count) missed").foregroundStyle(.secondary)
                    }
                    ProbeGrid(
                        total: data.count, answers: data.answers, filled: Double(data.answers.count)
                    )
                    .frame(height: 34)
                }
            }
        }.font(ui.type.metricLabel).monospacedDigit().accessibilityElement(children: .combine)
    }
}

struct RecordMark: View {
    @Environment(\.tensorTheme) private var ui
    @State private var expanded = false
    var body: some View {
        Label("New best in recent comparable runs", systemImage: "sparkle")
            .overlay(alignment: .leading) {
                Circle().stroke(ui.accent, lineWidth: 1)
                    .frame(width: 14, height: 14).scaleEffect(expanded ? 2.8 : 0.7)
                    .opacity(expanded || ui.motion.reduced ? 0 : 0.85)
                    .allowsHitTesting(false)
            }
            .onAppear { withAnimation(ui.motion.bloom) { expanded = true } }
            .font(.caption.weight(.medium)).foregroundStyle(ui.accent)
    }
}
