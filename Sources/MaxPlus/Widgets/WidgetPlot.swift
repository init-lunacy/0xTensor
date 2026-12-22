import Charts
import SwiftUI

/// The plot never scales its numeric values. Only the reveal mask moves. The
/// selected value survives expansion and pointer exit. Hover is transient.
struct WidgetPlot: View {
    @Environment(\.tensorTheme) private var ui
    let points: [WidgetDatum]
    let style: String
    let unit: String?
    let title: String?
    @State private var expanded = false
    @State private var shown = false
    @State private var selected: String?
    @State private var hover: String?
    private var focus: String? { hover ?? selected }

    var body: some View {
        VStack(alignment: .leading, spacing: ui.layout.small) {
            Chart {
                ForEach(points) { point in
                    let x = PlottableValue.value("Label", point.label)
                    let y = PlottableValue.value(unit ?? "Value", point.value)
                    if style == "bar" {
                        BarMark(x: x, y: y).cornerRadius(4).foregroundStyle(ui.accent.gradient)
                            .opacity(focus == nil || focus == point.label ? 1 : 0.48)
                    } else {
                        if style == "area" {
                            AreaMark(x: x, y: y).foregroundStyle(ui.accent.opacity(0.12).gradient)
                        }
                        LineMark(x: x, y: y).foregroundStyle(ui.accent)
                        PointMark(x: x, y: y).foregroundStyle(ui.accent)
                            .symbolSize(focus == point.label ? 82 : 22)
                    }
                }
                if let focus {
                    RuleMark(x: .value("Inspection", focus))
                        .foregroundStyle(ui.accent.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
            }
            .chartXSelection(value: $selected)
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Color.clear.allowsHitTesting(false)
                        .onContinuousHover { phase in
                            guard case .active(let location) = phase, let region = proxy.plotFrame,
                                geo[region].contains(location)
                            else {
                                hover = nil
                                return
                            }
                            hover = proxy.value(atX: location.x - geo[region].minX, as: String.self)
                        }
                }
            }
            .frame(height: expanded ? 380 : 210)
            .mask { Rectangle().scaleEffect(x: shown || ui.motion.reduced ? 1 : 0, anchor: .leading) }
            .animation(ui.motion.chart, value: shown)
            .animation(ui.motion.unfold, value: expanded)
            .animation(ui.motion.touch, value: focus)
            .accessibilityLabel(title ?? "Chart")
            HStack {
                Picker("Inspect value", selection: $selected) {
                    Text("Choose a point").tag(String?.none)
                    ForEach(points) { point in
                        Text("\(point.label): \(point.value.formatted()) \(unit ?? "")").tag(
                            Optional(point.label))
                    }
                }.pickerStyle(.menu).font(.caption)
                Spacer()
                Glyph(
                    expanded
                        ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    expanded ? "Collapse chart" : "Expand chart"
                ) { expanded.toggle() }
            }
            if let point = points.first(where: { $0.label == focus }) {
                Text("\(point.label) · \(point.value.formatted()) \(unit ?? "")")
                    .font(.caption.monospacedDigit()).foregroundStyle(ui.accent)
            } else {
                Text("Select a point to inspect its value").font(.caption).foregroundStyle(.secondary)
            }
        }.onAppear { shown = true }
    }
}
