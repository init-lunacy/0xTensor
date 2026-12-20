import Charts
import SwiftUI

/// Parsing never exposes a temporary code panel. Source appears only on explicit request.
struct WidgetFence: View {
    let code: String
    let language: String
    let streaming: Bool
    var complete: Bool = true
    var pendingOpening: Bool = false
    @AppStorage("interactiveAnswers") private var enabled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var document: WidgetDocument?
    @State private var parsedSource: String?
    @State private var sourceExpanded = false
    private var eligible: Bool { enabled && complete && language == "max-ui" }
    private var ready: Bool { eligible && parsedSource == code && document != nil }
    private var motion: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.22) }

    var body: some View {
        if language != "max-ui" {
            CodePanel(code: code, language: language, streaming: streaming)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if ready, let document {
                    WidgetCard(document: document).id(parsedSource)
                        .transition(.opacity)
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        if enabled && ((!complete && streaming) || (complete && parsedSource != code)) {
                            WidgetAssemblyPreview().frame(height: 100)
                        }
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: statusSymbol).foregroundStyle(Color.iris)
                                .font(.title3).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(statusTitle).font(.callout.weight(.semibold))
                                Text(statusDetail).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.mist, in: .rect(cornerRadius: 16))
                    .overlay { RoundedRectangle(cornerRadius: 16).stroke(Color.iris.opacity(0.16)) }
                    .accessibilityElement(children: .combine)
                }
                if !pendingOpening {
                    DisclosureGroup(isExpanded: $sourceExpanded) {
                        CodePanel(code: code, language: "max-ui", streaming: !complete && streaming)
                            .padding(.top, 8)
                    } label: {
                        Text("View source").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .animation(motion, value: ready)
            .task(id: eligible ? code : nil) {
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

    private var statusSymbol: String {
        if !complete { return streaming ? "rectangle.and.pencil.and.ellipsis" : "pause.circle" }
        if !enabled { return "rectangle.3.group" }
        return parsedSource == code ? "exclamationmark.circle" : "rectangle.3.group"
    }
    private var statusTitle: String {
        if !complete {
            return streaming ? "Creating interactive answer" : "Interactive answer interrupted"
        }
        if !enabled { return "Interactive answer available" }
        return parsedSource == code
            ? "This interactive answer could not be displayed" : "Preparing interactive answer"
    }
    private var statusDetail: String {
        if !complete {
            return streaming
                ? "The card will appear when this block is ready."
                : "This block was not finished. You can inspect its source below."
        }
        if !enabled {
            return "Enable Interactive answers in Settings → Answers, or view the source below."
        }
        return parsedSource == code
            ? "The format is invalid or unsupported. Your original source is preserved below."
            : "Preparing native controls on this device."
    }
}

/// A diagram scaffold and light sweep communicate assembly without inventing chart values.
/// The canvas is decorative; the adjacent status is the sole accessibility announcement.
private struct WidgetAssemblyPreview: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let phase =
                reduceMotion
                ? 0.5
                : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
            Canvas { context, size in
                let inset: CGFloat = 14
                let center = size.height / 2
                let xs: [CGFloat] = [inset + 28, size.width / 2, size.width - inset - 28]
                var rail = Path()
                rail.move(to: CGPoint(x: xs[0], y: center))
                rail.addLine(to: CGPoint(x: xs[2], y: center))
                context.stroke(
                    rail, with: .color(.iris.opacity(0.14)),
                    style: StrokeStyle(lineWidth: 1, dash: [4, 5]))
                for (index, x) in xs.enumerated() {
                    let rect = CGRect(x: x - 27, y: center - 21, width: 54, height: 42)
                    let path = Path(roundedRect: rect, cornerRadius: 10)
                    let glow =
                        reduceMotion
                        ? 0.08 : max(0, 1 - abs(phase * 4 - Double(index) - 0.5)) * 0.16 + 0.04
                    context.fill(path, with: .color(.iris.opacity(glow)))
                    context.stroke(path, with: .color(.iris.opacity(0.22)), lineWidth: 1)
                    let slot = CGRect(x: x - 14, y: center - 2, width: 28, height: 4)
                    context.fill(
                        Path(roundedRect: slot, cornerRadius: 2), with: .color(.iris.opacity(0.2)))
                }
            }
            .overlay {
                if !reduceMotion {
                    GeometryReader { geometry in
                        LinearGradient(
                            colors: [.clear, Color.iris.opacity(0.07), .clear], startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: geometry.size.width * 0.35)
                        .offset(x: geometry.size.width * (phase * 1.35 - 0.35))
                    }.clipped()
                }
            }
            .background(Color.iris.opacity(0.025), in: .rect(cornerRadius: 12))
        }
        .accessibilityHidden(true)
    }
}

struct WidgetCard: View {
    let document: WidgetDocument
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 6) {
                Image(systemName: "rectangle.3.group").foregroundStyle(Color.iris)
                Text("INTERACTIVE").tracking(1.5).accessibilityLabel("Interactive answer")
                Spacer()
                Text("Local controls").foregroundStyle(.secondary)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var motion: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.2) }
    @State private var appeared = false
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
                    .accessibilityValue("\(checked.count) of \(options.count) complete")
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
                    .opacity(reduceMotion || appeared ? 1 : 0)
                    .offset(y: reduceMotion || appeared ? 0 : 5)
                    .animation(
                        reduceMotion ? nil : .easeOut(duration: 0.28).delay(Double(index) * 0.035),
                        value: appeared)
                    if index < options.count - 1 {
                        Image(systemName: "arrow.down").font(.caption2).foregroundStyle(.tertiary).frame(
                            width: 26)
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .onAppear { withAnimation(motion) { appeared = true } }
            .animation(motion, value: checked)
            .animation(motion, value: selected)
            .animation(motion, value: chartSelection)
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
            .opacity(reduceMotion || appeared ? 1 : 0)
            .scaleEffect(x: 1, y: reduceMotion || appeared ? 1 : 0.94, anchor: .bottom)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: appeared)
            .accessibilityLabel(item.title ?? "Chart")
            Picker("Inspect value", selection: $chartSelection) {
                Text("Choose a point").tag(String?.none)
                ForEach(points) { point in
                    Text("\(point.label): \(point.value.formatted()) \(unit ?? "")")
                        .tag(Optional(point.label))
                }
            }.pickerStyle(.menu).font(.caption)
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
                    "0xTensor can include native controls when they make a response easier to explore. Source is always available beneath each card."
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
