import Charts
import SwiftUI

/// Only the Mac's bounded, data-only schema reaches native controls.
struct InteractiveCard: View {
    @Environment(\.phoneUI) private var ui
    let block: WidgetStream.Block
    let streaming: Bool
    @State private var parsed: WidgetDocument?
    @State private var completedSource: String?
    private var pending: Bool { streaming && !block.interrupted && !block.complete }

    var body: some View {
        VStack(alignment: .leading, spacing: ui.gap) {
            if pending || (block.complete && completedSource != block.source && ui.choices.cards) {
                HStack(spacing: 10) {
                    ActivityInk(motif: .chart)
                    Text("Building visualization").font(.footnote.weight(.medium))
                }.padding(ui.gap).transition(.opacity)
            } else if let parsed, ui.choices.cards, completedSource == block.source {
                if let title = parsed.title { Text(verbatim: title).font(.headline) }
                ForEach(parsed.items) { item in
                    ItemView(item: item).transition(.opacity)
                }
                if let caption = parsed.caption { Text(verbatim: caption).font(.caption).foregroundStyle(.secondary) }
            } else {
                Label(!ui.choices.cards ? "Interactive answers off" : block.complete ? "Card unavailable" : "Card interrupted", systemImage: "rectangle.dashed")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if !pending {
                DisclosureGroup("View source") {
                    Listing(code: block.source, language: "json")
                }.font(.caption).foregroundStyle(.secondary)
            }
        }.padding(ui.inset - 3).phoneSurface(ui)
            .animation(ui.motion, value: completedSource)
            .task(id: block.complete && ui.choices.cards ? block.source : nil) {
                guard block.complete, ui.choices.cards else { return }
                parsed = try? WidgetParser.parse(block.source)
                completedSource = block.source
            }
    }
}

private struct ItemView: View {
    let item: WidgetItem
    @State private var checked: Set<String> = []
    @State private var choice: String?
    @State private var amount: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title = item.title { Text(verbatim: title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary) }
            switch item.content {
            case .text(let text): Text(verbatim: text)
            case let .metric(value, detail):
                Text(verbatim: value).font(.title2.bold().monospacedDigit())
                if let detail { Text(verbatim: detail).foregroundStyle(.secondary).font(.footnote) }
            case let .chart(points, style, unit):
                InspectablePlot(points: points, style: style, unit: unit)
            case .checklist(let options):
                ForEach(options) { option in
                    Toggle(isOn: Binding(get: { checked.contains(option.id) }, set: { on in
                        if on { checked.insert(option.id) } else { checked.remove(option.id) }
                    })) { Text(verbatim: option.label) }
                    if let detail = option.detail { Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary) }
                }
            case .choice(let options):
                ForEach(options) { option in
                    Button {
                        choice = option.id
                    } label: {
                        Label(option.label, systemImage: choice == option.id ? "checkmark.circle.fill" : "circle")
                            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                    }
                    if choice == option.id, let detail = option.detail { Text(verbatim: detail).font(.callout) }
                }
            case let .slider(low, high, step, value, unit):
                Text((amount ?? value).formatted() + " " + (unit ?? "")).monospacedDigit()
                Slider(value: Binding(get: { amount ?? value }, set: { amount = $0 }), in: low...high, step: step)
                    .accessibilityLabel(item.title ?? "Value")
            case .diagram(let options):
                ForEach(options) { option in
                    Label(option.label, systemImage: "circle.fill").font(.subheadline.weight(.medium))
                    if let detail = option.detail { Text(verbatim: detail).foregroundStyle(.secondary).font(.footnote) }
                    if option.id != options.last?.id { Image(systemName: "arrow.down").font(.caption) }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct InspectablePlot: View {
    @Environment(\.phoneUI) private var ui
    let points: [WidgetDatum]
    let style: String
    let unit: String?
    @State private var selection: String?
    @State private var last: String?
    @State private var expanded = false
    @State private var appeared = false

    private var point: WidgetDatum? {
        points.first { $0.label == (selection ?? last) } ?? points.last
    }
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Menu {
                    ForEach(points) { item in
                        Button(item.label + " · " + item.value.formatted()) { last = item.label }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text(verbatim: point?.label ?? "Choose a point")
                            Image(systemName: "chevron.down").font(.caption2)
                        }.font(.caption).foregroundStyle(.secondary)
                        Text((point?.value.formatted() ?? "—") + " " + (unit ?? ""))
                            .font(.title3.bold().monospacedDigit()).contentTransition(.numericText())
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Button(expanded ? "Collapse" : "Expand", systemImage: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                    expanded.toggle()
                }.labelStyle(.iconOnly).frame(width: 42, height: 42)
            }
            Chart {
                ForEach(points) { sample in
                    if style == "bar" {
                        BarMark(x: .value("Label", sample.label), y: .value("Value", sample.value))
                            .foregroundStyle(ui.accent.opacity(sample.label == point?.label ? 1 : 0.37)).cornerRadius(4)
                    } else {
                        if style == "area" {
                            AreaMark(x: .value("Label", sample.label), y: .value("Value", sample.value))
                                .foregroundStyle(.linearGradient(colors: [ui.accent.opacity(0.25), ui.accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        }
                        LineMark(x: .value("Label", sample.label), y: .value("Value", sample.value))
                            .foregroundStyle(ui.accent)
                    }
                }
                if let point, style != "bar" {
                    RuleMark(x: .value("Label", point.label)).foregroundStyle(ui.accent.opacity(0.23))
                    PointMark(x: .value("Label", point.label), y: .value("Value", point.value)).foregroundStyle(ui.accent)
                }
            }
            .chartXSelection(value: $selection)
            .chartXAxis { AxisMarks(values: points.enumerated().compactMap { $0.offset % max(1, (points.count + 4) / 5) == 0 ? $0.element.label : nil }) }
            .frame(height: expanded ? 320 : 168)
            .padding(.vertical, 9)
            .mask { Rectangle().scaleEffect(x: appeared || ui.reduced ? 1 : 0, anchor: .leading) }
            .onAppear { withAnimation(ui.motion) { appeared = true } }
            .onChange(of: selection) { _, value in if let value { last = value } }
            .sensoryFeedback(.selection, trigger: last) { _, _ in ui.choices.haptics }
        }.animation(ui.motion, value: expanded)
    }
}
