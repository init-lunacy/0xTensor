#if DEBUG
    import SwiftUI

    struct RunChart: View {
        @Environment(\.directionStyle) private var s
        @State private var chosen = 5
        let count: Int
        var preview = false
        var metric = SampleMetric.speed
        @State private var hover: Int?
        @State private var revealed = false
        private var active: Int { min(count, hover ?? chosen) }

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(
                        s.instrument
                            ? metric.rawValue.uppercased() + "  /  " + metric.units.uppercased()
                            : metric.rawValue
                    ).font(s.font(12, .semibold))
                    Spacer()
                    if let point = SampleRun.all.first(where: { $0.id == active }) {
                        Text(
                            String(
                                format: "%02d   %.1f tok/s   %.1f GiB   %d/14", point.id, point.rate,
                                point.memory, point.score)
                        )
                        .font(s.meta).foregroundStyle(s.accent)
                    }
                }
                HStack(alignment: .bottom, spacing: s.instrument ? 5 : 14) {
                    ForEach(SampleRun.all) { run in
                        Button {
                            chosen = run.id
                        } label: {
                            VStack(spacing: 6) {
                                ChartMark(
                                    height: metric.value(run) / metric.maximum * 84,
                                    label: metric.label(run), selected: active == run.id,
                                    visible: run.id <= count && (revealed || s.reduced)
                                )
                                .frame(height: 105)
                                .animation(s.settle?.delay(Double(run.id - 1) * 0.023), value: revealed)
                                Text(String(format: "%02d", run.id)).font(s.meta)
                                    .foregroundStyle(run.id == active ? s.accent : s.muted)
                            }.frame(maxWidth: .infinity).contentShape(Rectangle())
                        }.buttonStyle(.plain).onHover { over in
                            if over { hover = run.id } else if hover == run.id { hover = nil }
                        }.disabled(run.id > count || preview)
                            .accessibilityLabel(
                                "Run \(run.id), \(run.rate) tokens per second, \(run.score) of 14"
                            )
                            .accessibilityAddTraits(run.id == chosen ? .isSelected : [])
                    }
                }.background {
                    VStack(spacing: 0) {
                        ForEach(0..<4, id: \.self) { _ in
                            LabRule()
                            Spacer()
                        }
                    }.padding(.bottom, 18)
                }
            }.padding(15)
                .background(s.rail.opacity(0.62), in: .rect(cornerRadius: s.radius))
                .overlay { RoundedRectangle(cornerRadius: s.radius).stroke(s.line) }
                .onAppear { revealed = true }
                .onChange(of: s.direction) { hover = nil }
        }
    }

    private struct ChartMark: View {
        @Environment(\.directionStyle) var s
        let height: Double
        let label: String
        let selected: Bool
        let visible: Bool
        var body: some View {
            let ink = selected ? s.accent : (s.dither ? s.accent.opacity(0.42) : s.ink.opacity(0.29))
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                if visible { Text(label).font(s.meta).foregroundStyle(s.muted).padding(.bottom, 4) }
                Group {
                    switch s.direction {
                    case .precision:
                        UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3).fill(ink)
                    case .dither:
                        Canvas { c, size in
                            var p = Path()
                            for y in stride(from: 0, to: Int(size.height), by: 3) {
                                for x in stride(from: 0, to: Int(size.width), by: 3) {
                                    if y > 13 || ((x * 31) ^ (y * 17)) % 15 < y + 3 {
                                        p.addRect(CGRect(x: x, y: y, width: 2, height: 2))
                                    }
                                }
                            }
                            c.fill(p, with: .color(ink))
                        }
                    case .instrument:
                        Canvas { c, size in
                            for i in stride(from: 0, to: Int(size.height), by: 5) {
                                let rect = CGRect(
                                    x: 0, y: size.height - Double(i) - 4, width: size.width, height: 4)
                                c.fill(Path(rect), with: .color(ink))
                            }
                        }
                    }
                }.frame(height: height)
                    .scaleEffect(y: visible || s.dither ? 1 : 0.01, anchor: .bottom)
                    .modifier(ResolveMask(fraction: visible ? 1 : 0, pixels: s.dither))
                    .animation(s.settle, value: visible)
            }.animation(s.touch, value: selected)
        }
    }

#endif
