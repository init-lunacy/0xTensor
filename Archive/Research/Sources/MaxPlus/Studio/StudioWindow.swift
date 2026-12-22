import SwiftUI

extension Workspace {
    func openStudio(_ open: OpenWindowAction, page: StudioPage? = nil) {
        guard ready, !locked, !engine.standalone else { return }
        studioDestination = lab.running ? (lab.studio.active ? .autopilot : .results) : (page ?? .guided)
        open(id: StudioWindow.id)
    }
}

struct StudioCommand: View {
    @Environment(\.openWindow) private var open
    let store: Workspace
    let feedback: CommandFeedback

    var body: some View {
        Button("Model Studio…") {
            feedback.acknowledge("⌥⌘M")
            store.openStudio(open)
        }.keyboardShortcut("m", modifiers: [.command, .option])
            .disabled(store.locked || !store.ready)
    }
}

struct StudioWindow: View {
    static let id = "model-studio"
    @Environment(Workspace.self) private var store
    @Environment(\.dismissWindow) private var close
    var body: some View {
        Group {
            if store.ready && !store.locked && !store.engine.standalone {
                ModelStudio().modifier(PaneArrival(anchor: .leading, studio: true))
            } else {
                ContentUnavailableView("Open 0xTensor to continue", systemImage: "lock")
            }
        }
        .onChange(of: store.locked) { _, locked in
            if locked { close(id: Self.id) }
        }
    }
}

/// Read only the engine's existing snapshot. The inspector never polls or starts work.
struct StudioInspector: View {
    @Environment(Workspace.self) private var store
    @Environment(\.tensorTheme) private var ui
    @Binding var page: StudioPage

    var body: some View {
        let status = store.engineStatus
        let lab = store.lab
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if ![.model, .guided].contains(page) { ModelIdentityView(placement: .inspector) }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Last decode").font(.callout).foregroundStyle(.secondary)
                    Text(status.decode ?? "No sample").font(.title2.weight(.semibold))
                        .monospacedDigit().contentTransition(.numericText())
                    if let memory = status.memory { row("Working set", memory) }
                    if let peak = status.peak { row("Peak", peak) }
                    if let budget = status.budget { row("Budget", budget) }
                    if let stats = status.stats, let limit = stats.memory_governor?.limit_bytes, limit > 0 {
                        let used = Double(stats.memory_actual.current_bytes) / Double(limit)
                        ProgressView(value: min(1, max(0, used)))
                            .tint(used >= 1 ? .orange : ui.accent).accessibilityLabel("Budget used")
                    }
                    if let context = status.context { row("Context", context) }
                    if let cache = status.cache { row("Cache", cache) }
                }
                Divider()
                if lab.running {
                    Label("Live experiment", systemImage: "waveform.path.ecg").font(.headline)
                    Text(lab.status).fixedSize(horizontal: false, vertical: true)
                    ProgressView(value: lab.progress).accessibilityLabel("Experiment progress")
                    if lab.live.count > 0 {
                        row("Checked", "\(lab.live.answers.count) / \(lab.live.count)")
                        row("Passed", "\(lab.live.answers.filter { $0 }.count)")
                    }
                    let target: StudioPage = lab.studio.active ? .autopilot : .results
                    if page != target { Button("View live run") { page = target } }
                } else if page == .guided {
                    Text("How verification works").font(.headline)
                    Label("Screen alternatives on short local tasks.", systemImage: "1.circle")
                    Label("Repeat the 106 questions in two orders.", systemImage: "2.circle")
                    Label("Review gains and losses before switching.", systemImage: "3.circle")
                    path(.evidence, "Inspect local experiments and their limits.")
                } else {
                    Text("Compare on this Mac").font(.headline)
                    path(.autopilot, "Explore compatible engines and settings automatically.")
                    path(.automatic, "Screen profiles and recheck finalists against a baseline.")
                    path(.optimize, "Choose candidates, limits and scoring weights yourself.")
                }
                if let run = lab.report, !lab.running {
                    Divider()
                    Text("Selected comparison").font(.headline)
                    Text(run.winner?.trial.label ?? (run.finished ? "No qualifying profile" : "Incomplete run"))
                    Button("View results") { page = .results }
                }
            }.padding(20).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
        }.background(InterfaceTheme.rail)
    }

    private func path(_ target: StudioPage, _ description: String) -> some View {
        Button { page = target } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Label(target.rawValue, systemImage: target.icon).fontWeight(.medium)
                    Spacer()
                    Image(systemName: page == target ? "checkmark" : "chevron.right").font(.caption)
                }
                Text(description).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(8).background(page == target ? ui.selection : Color.clear, in: .rect(cornerRadius: ui.corner(.row)))
        }.buttonStyle(SoftButton(.row))
    }

    private func row(_ label: String, _ value: String) -> some View {
        LabeledContent(label) { Text(value).monospacedDigit().multilineTextAlignment(.trailing) }
    }
}
