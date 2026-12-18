import Charts
import SwiftUI

/// Only finalized fences are parsed. Toggling the preference never changes the source answer.
struct WidgetFence: View {
    let code: String
    let language: String
    let streaming: Bool
    @AppStorage("interactiveAnswers") private var enabled = false
    @State private var document: WidgetDocument?
    @State private var parsedSource: String?
    private var eligible: Bool { enabled && !streaming && language == "max-ui" }

    var body: some View {
        Group {
            if eligible, let document, parsedSource == code {
                WidgetCard(document: document).id(parsedSource)
            } else {
                CodePanel(code: code, language: language, streaming: streaming)
            }
        }
        .task(id: eligible ? code : "") {
            guard eligible, parsedSource != code else { return }
            let source = code
            let result = await Task.detached(priority: .utility) {
                try? WidgetParser.parse(source)
            }.value
            guard !Task.isCancelled else { return }
            document = result
            parsedSource = source
        }
    }
}

struct WidgetCard: View {
    let document: WidgetDocument
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 6) {
                Image(systemName: "rectangle.3.group").foregroundStyle(Color.iris)
                Text("INTERACTIVE").tracking(1.5)
                Spacer()
                Text("Local controls").foregroundStyle(.tertiary)
            }.font(.system(size: 10, weight: .semibold))
            if let title = document.title { Text(title).font(.title3.weight(.semibold)) }
            if let caption = document.caption {
                Text(caption).font(.callout).foregroundStyle(.secondary)
            }
            ForEach(document.items) { item in
                WidgetItemView(item: item)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.mist, in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).stroke(Color.iris.opacity(0.16)) }
        .tint(.iris)
    }
}

private struct WidgetItemView: View {
    let item: WidgetItem
    @State private var checked: Set<String> = []
    @State private var selected: String?
    @State private var sliderValue: Double?
    @State private var chartSelection: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title = item.title { Text(title).font(.callout.weight(.semibold)) }
            switch item.content {
            case .text(let text): Text(text).font(.body)
            case .metric(let value, let detail):
                Text(value).font(.system(size: 32, weight: .semibold, design: .rounded)).foregroundStyle(
                    Color.iris)
                if let detail { Text(detail).font(.callout).foregroundStyle(.secondary) }
            case .chart(let points, let style, let unit):
                chart(points, style: style, unit: unit)
            case .checklist(let options):
                ProgressView(value: Double(checked.count), total: Double(options.count))
                    .accessibilityLabel("Checklist progress")
                Text("\(checked.count) of \(options.count) complete").font(.caption).foregroundStyle(
                    .secondary)
                ForEach(options) { option in
                    Toggle(
                        isOn: Binding(
                            get: { checked.contains(option.id) },
                            set: { on in
                                if on { checked.insert(option.id) } else { checked.remove(option.id) }
                            })
                    ) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(option.label).strikethrough(checked.contains(option.id))
                            if let detail = option.detail {
                                Text(detail).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }.toggleStyle(.checkbox)
                }
            case .choice(let options):
                ForEach(options) { option in
                    Button {
                        selected = selected == option.id ? nil : option.id
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(
                                systemName: selected == option.id ? "largecircle.fill.circle" : "circle"
                            ).foregroundStyle(Color.iris)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(option.label).fontWeight(.medium)
                                if selected == option.id, let detail = option.detail {
                                    Text(detail).font(.callout).foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                selected == option.id
                                    ? Color.iris.opacity(0.09) : Color.primary.opacity(0.025),
                                in: .rect(cornerRadius: 9))
                    }.buttonStyle(.plain).accessibilityAddTraits(
                        selected == option.id ? .isSelected : [])
                }
            case .slider(let lower, let upper, let step, let initial, let unit):
                let current = sliderValue ?? initial
                HStack {
                    Text(current.formatted(.number.precision(.fractionLength(0...3)))).font(
                        .title2.monospacedDigit())
                    if let unit { Text(unit).foregroundStyle(.secondary) }
                    Spacer()
                    Button("Reset") { sliderValue = initial }.buttonStyle(.plain).font(.caption)
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(get: { sliderValue ?? initial }, set: { sliderValue = $0 }),
                    in: lower...upper, step: step
                )
                .accessibilityLabel(item.title ?? "Adjust value")
                HStack {
                    Text(lower.formatted())
                    Spacer()
                    Text(upper.formatted())
                }.font(.caption).foregroundStyle(.secondary)
            case .diagram(let options):
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(index + 1)").font(.caption.weight(.semibold)).foregroundStyle(Color.iris)
                            .frame(width: 26, height: 26).background(
                                Color.iris.opacity(0.1), in: .circle)
                        DisclosureGroup(
                            isExpanded: Binding(
                                get: { checked.contains(option.id) },
                                set: { on in
                                    if on {
                                        checked.insert(option.id)
                                    } else {
                                        checked.remove(option.id)
                                    }
                                })
                        ) {
                            if let detail = option.detail {
                                Text(detail).font(.callout).foregroundStyle(.secondary).frame(
                                    maxWidth: .infinity, alignment: .leading
                                ).padding(.top, 5)
                            }
                        } label: {
                            Text(option.label).font(.callout.weight(.medium))
                        }
                    }
                    if index < options.count - 1 {
                        Image(systemName: "arrow.down").font(.caption2).foregroundStyle(.tertiary).frame(
                            width: 26)
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chart(_ points: [WidgetDatum], style: String, unit: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Chart(points) { point in
                if style == "bar" {
                    BarMark(x: .value("Label", point.label), y: .value(unit ?? "Value", point.value))
                        .cornerRadius(4).foregroundStyle(Color.iris.gradient)
                } else {
                    if style == "area" {
                        AreaMark(
                            x: .value("Label", point.label), y: .value(unit ?? "Value", point.value)
                        )
                        .foregroundStyle(Color.iris.opacity(0.12).gradient)
                    }
                    LineMark(x: .value("Label", point.label), y: .value(unit ?? "Value", point.value))
                        .foregroundStyle(Color.iris)
                    PointMark(x: .value("Label", point.label), y: .value(unit ?? "Value", point.value))
                        .foregroundStyle(Color.iris)
                }
            }
            .chartXSelection(value: $chartSelection)
            .frame(height: 210)
            .accessibilityLabel(item.title ?? "Chart")
            if let point = points.first(where: { $0.label == chartSelection }) {
                Text("\(point.label) · \(point.value.formatted()) \(unit ?? "")").font(
                    .caption.monospacedDigit()
                ).foregroundStyle(Color.iris)
            } else {
                Text("Select a point to inspect its value").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct WidgetPreferences: View {
    @AppStorage("interactiveAnswers") private var enabled = false
    var body: some View {
        SettingsList {
            SettingsGroup(
                "Local answers",
                note:
                    "Max Plus can include native controls when they make a response easier to explore. Turn this off to view the original JSON."
            ) {
                SettingToggle("Interactive answers", "rectangle.3.group", $enabled)
            }
            SettingsGroup(
                "Supported views",
                note:
                    "Interactions stay in this view. They cannot run code, read files, send messages or tell the model your selections. Resetting the view resets its controls."
            ) {
                VStack(alignment: .leading, spacing: 17) {
                    Label("Charts with inspectable values", systemImage: "chart.bar.xaxis")
                    Label("Checklists and choices", systemImage: "checklist")
                    Label("Diagrams and adjustable values", systemImage: "slider.horizontal.3")
                }.padding(16)
            }
        }
    }
}
