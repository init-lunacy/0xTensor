import SwiftUI

/// Parsing never exposes a temporary code panel. Source appears only on explicit request.
struct WidgetFence: View {
    @Environment(\.tensorTheme) private var ui
    let code: String
    let language: String
    let streaming: Bool
    var complete: Bool = true
    var pendingOpening: Bool = false
    @AppStorage("interactiveAnswers") private var enabled = false
    @State private var document: WidgetDocument?
    @State private var parsedSource: String?
    @State private var sourceExpanded = false
    private var eligible: Bool { enabled && complete && language == "max-ui" }
    private var ready: Bool { eligible && parsedSource == code && document != nil }
    private var motion: Animation? { ui.motion.widgetAssembly }

    var body: some View {
        if language != "max-ui" {
            CodePanel(code: code, language: language, streaming: streaming)
        } else {
            VStack(alignment: .leading, spacing: ui.layout.gap) {
                if ready, let document {
                    WidgetCard(document: document).id(parsedSource)
                        .transition(.opacity)
                } else {
                    VStack(alignment: .leading, spacing: ui.layout.padding) {
                        if enabled && ((!complete && streaming) || (complete && parsedSource != code)) {
                            WidgetAssembly(kind: assemblyMark)
                        }
                        HStack(alignment: .top, spacing: ui.layout.inset) {
                            Image(systemName: statusSymbol).foregroundStyle(ui.accent)
                                .font(.title3).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(statusTitle).font(.callout.weight(.semibold))
                                Text(statusDetail).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    .tensorSurface(.surface, fill: InterfaceTheme.rail, border: ui.border)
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

    /// A bounded display hint only. The schema parser still owns the complete document.
    private var assemblyMark: MatrixMotif {
        code.prefix(2048).contains(/"type"\s*:\s*"chart"/) ? .chart : .loading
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

struct WidgetCard: View {
    @Environment(\.tensorTheme) private var ui
    let document: WidgetDocument
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: ui.layout.tight) {
                Image(systemName: "rectangle.3.group").foregroundStyle(ui.accent)
                Text("INTERACTIVE").tracking(1.5).accessibilityLabel("Interactive answer")
                Spacer()
                Text("Local controls").foregroundStyle(.secondary)
            }.font(.system(size: ui.type.micro, weight: .semibold))
            if let title = document.title { Text(title).font(.title3.weight(.semibold)) }
            if let caption = document.caption {
                Text(caption).font(.callout).foregroundStyle(.secondary)
            }
            ForEach(Array(document.items.enumerated()), id: \.element.id) { index, item in
                WidgetItemView(item: item)
                    .modifier(EntryMotion(index: index))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tensorSurface(.surface, fill: InterfaceTheme.rail, border: ui.border)
        .tint(ui.accent)
    }
}

private struct WidgetItemView: View {
    @Environment(\.tensorTheme) private var ui
    let item: WidgetItem
    private var motion: Animation? { ui.motion.widgetChange }
    @State private var appeared = false
    @State private var checked: Set<String> = []
    @State private var selected: String?
    @State private var sliderValue: Double?
    var body: some View {
        VStack(alignment: .leading, spacing: ui.layout.gap) {
            if let title = item.title { Text(title).font(.callout.weight(.semibold)) }
            switch item.content {
            case .text(let text): Text(text).font(.body)
            case .metric(let value, let detail):
                Text(value).font(.system(size: ui.type.metric, weight: .semibold, design: .default))
                    .foregroundStyle(
                        ui.accent)
                if let detail { Text(detail).font(.callout).foregroundStyle(.secondary) }
            case .chart(let points, let style, let unit):
                WidgetPlot(points: points, style: style, unit: unit, title: item.title)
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
                        HStack(alignment: .top, spacing: ui.layout.gap) {
                            Image(
                                systemName: selected == option.id ? "largecircle.fill.circle" : "circle"
                            ).foregroundStyle(ui.accent)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(option.label).fontWeight(.medium)
                                if selected == option.id, let detail = option.detail {
                                    Text(detail).font(.callout).foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                        }.padding(ui.layout.inset).frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                selected == option.id
                                    ? ui.accent.opacity(0.09) : Color.primary.opacity(0.025),
                                in: .rect(cornerRadius: ui.corner(.control)))
                    }.buttonStyle(.plain).accessibilityAddTraits(
                        selected == option.id ? .isSelected : [])
                }
            case .slider(let lower, let upper, let step, let initial, let unit):
                let current = sliderValue ?? initial
                HStack {
                    Text(current.formatted(.number.precision(.fractionLength(0...3)))).font(
                        .title2.monospacedDigit()
                    )
                    .contentTransition(ui.motion.reduced ? .identity : .numericText(value: current))
                    .animation(ui.motion.touch, value: current)
                    if let unit { Text(unit).foregroundStyle(.secondary) }
                    Spacer()
                    Button("Reset") { sliderValue = initial }.buttonStyle(.plain).font(.caption)
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { sliderValue ?? initial },
                        set: { next in
                            if next != current && (next == lower || next == upper || next == initial) {
                                Detent.feedback()
                            }
                            sliderValue = next
                        }),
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
                    HStack(alignment: .top, spacing: ui.layout.inset) {
                        Text("\(index + 1)").font(.caption.weight(.semibold)).foregroundStyle(ui.accent)
                            .frame(width: 26, height: 26).background(
                                ui.accent.opacity(0.1), in: .circle)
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
                    .opacity(ui.motion.reduced || appeared ? 1 : 0)
                    .offset(y: ui.motion.reduced || appeared ? 0 : 5)
                    .animation(
                        ui.motion.widgetItem(index),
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

    }

}

struct WidgetPreferences: View {
    @Environment(\.tensorTheme) private var ui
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
                }.padding(ui.layout.section)
            }
        }
    }
}
