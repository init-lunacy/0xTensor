#if DEBUG
    import SwiftUI

    /// A single bounded pass while the sample reply prepares its chart. No timer of its own.
    struct ActivityStudy: View {
        @Environment(\.directionStyle) private var s
        let progress: Double
        var body: some View {
            let t = s.reduced ? 0.5 : min(1, progress * 2)
            VStack(spacing: 8) {
                Canvas { c, size in
                    let center = Double(size.height) / 2
                    switch s.direction {
                    case .precision:
                        PrecisionScan.draw(in: &c, size: size, phase: t, ink: s.ink, accent: s.accent)
                    case .dither:
                        var bands = [Path(), Path(), Path(), Path()]
                        for x in stride(from: 0, to: Int(size.width), by: 4) {
                            let u = Double(x) / Double(size.width)
                            let base: Double = sin(12 * u - t * 13)
                            let wave: Double = base + 0.55 * cos(24 * u + t * 7)
                            let width = 3 + exp(-pow((u - t) * 4, 2)) * 21
                            let offset = wave * 16 * sin(u * Double.pi)
                            for y in stride(from: 0, to: Int(size.height), by: 4) {
                                let seed: Int = (x * 73) ^ (y * 153)
                                let mixed: Int = seed ^ (x * y * 7)
                                let noise = Double(mixed & 255) / 255.0
                                let energy =
                                    1.2 - abs((Double(y) - center - offset) / width) + noise * 0.53
                                if energy > 0 {
                                    bands[min(3, Int(energy * 2.4))].addRect(
                                        CGRect(x: Double(x), y: Double(y), width: 2.6, height: 2.6))
                                }
                            }
                        }
                        for (i, path) in bands.enumerated() {
                            let colors = [
                                s.muted.opacity(0.35), s.accent.opacity(0.55), s.accent, s.ink,
                            ]
                            c.fill(path, with: .color(colors[i]))
                        }
                    case .instrument:
                        let pitch = Double(size.width) / 48
                        for i in 0..<48 {
                            let signal = abs(
                                sin(Double(i) * 0.17 + 5 * t) * cos(Double(i) * 0.4 - t * 9))
                            for j in 0..<12 {
                                let filled = j <= Int(11 * signal)
                                let ink = filled ? (j > 7 ? s.accent : s.ink.opacity(0.75)) : s.line
                                let rect = CGRect(
                                    x: Double(i) * pitch, y: Double(size.height) - Double(j + 1) * 8,
                                    width: pitch - 2, height: 6)
                                c.fill(Path(rect), with: .color(ink))
                            }
                        }
                    }
                }.frame(height: 112).accessibilityHidden(true)
                HStack {
                    Text(s.instrument ? "RUN MATRIX" : "Benchmark samples")
                    Spacer()
                    Text("06  /  M4").monospacedDigit()
                }.foregroundStyle(s.muted).font(s.meta)
            }.padding(15).background(s.rail.opacity(0.6), in: .rect(cornerRadius: s.radius))
        }
    }

#endif
