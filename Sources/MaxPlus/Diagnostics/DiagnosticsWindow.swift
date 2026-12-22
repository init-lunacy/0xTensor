#if DEBUG
import SwiftUI
import Charts

struct DiagnosticsWindow: View {
    static let id = "local-diagnostics"
    @Environment(Workspace.self) private var store
    @Environment(\.tensorTheme) private var ui
    @Environment(\.openWindow) private var open
    @State private var simulation = false
    private let session = TraceSession.shared

    var body: some View {
        Group {
            if store.locked {
                ContentUnavailableView("Unlock 0xTensor", systemImage: "lock")
            } else if simulation {
                InterfaceGallery(page: .transitions)
            } else {
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    dashboard(session.current, session.baseline)
                }
                .onAppear { session.attach() }
                .onDisappear { session.detach() }
            }
        }
        .frame(minWidth: 940, minHeight: 610)
        .toolbar {
            Picker("Workspace", selection: $simulation) {
                Text("Live").tag(false)
                Text("Rehearse").tag(true)
            }.pickerStyle(.segmented).fixedSize()
            Button("Gallery", systemImage: "square.grid.2x2") { open(id: "interface-gallery") }
        }
    }

    private func ms(_ value: Double?) -> String {
        value.map { String(format: "%.1f ms", $0) } ?? "—"
    }

    private func dashboard(_ run: ReplyTrace?, _ pin: ReplyTrace?) -> some View {
        let status = store.engineStatus
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                HStack { PrecisionMark(size: 18); Text("Diagnostics").font(.title3.bold()) }
                EngineMetrics(status: status, signal: PresenceSignal.read(store))
                LabeledContent("Peak", value: status.peak ?? "—")
                LabeledContent("Budget", value: status.budget ?? "—")
                Divider()
                Button("Pin finished reply", systemImage: "pin") { session.pin() }
                    .disabled(run?.marks[.finish] == nil)
                Button("Clear measurements", systemImage: "trash") { session.clear() }
                Spacer()
                Text("In memory only. Closing Live clears both measurements.").font(.caption).foregroundStyle(.secondary)
            }.padding(18).frame(width: 254).background(RailSurface())
            Divider()
            if let run {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Response timeline").font(.title2.bold())
                            Spacer()
                            if let speed = run.speed { Text(String(format: "%.1f tok/s", speed)) }
                        }
                        Grid(alignment: .trailing, horizontalSpacing: 22, verticalSpacing: 7) {
                            GridRow {
                                Text("Since send").gridColumnAlignment(.leading)
                                Color.clear.frame(height: 1)
                                Text("Current")
                                Text("Pinned")
                            }.foregroundStyle(.secondary)
                            ForEach(ReplyTrace.Stage.allCases, id: \.self) { stage in
                                let value = run.marks[stage]
                                GridRow {
                                    Text(stage.rawValue)
                                    ProgressView(value: (value ?? 0) / max(1, run.marks.values.max() ?? 1))
                                        .tint(ui.accent)
                                    Text(ms(value))
                                    Text(ms(pin?.marks[stage])).foregroundStyle(.secondary)
                                }
                            }
                        }
                        Divider()
                        HStack {
                            Text("Display link").font(.headline)
                            Spacer()
                            Text("P95  " + ms(run.p95))
                            Text("Pinned  " + ms(pin?.p95)).foregroundStyle(.secondary)
                            Text("\(run.late) late")
                        }
                        let samples = Array(run.gaps.suffix(150))
                        Chart(samples.indices, id: \.self) { i in
                            LineMark(x: .value("Tick", i), y: .value("Gap in ms", samples[i]))
                                .foregroundStyle(ui.accent)
                        }.chartXAxis(.hidden).frame(height: 82)
                        HStack {
                            Text("Markdown  \(ms(run.markdown)) · \(run.renders) passes")
                            Spacer()
                            Text("Highlighting  " + ms(run.syntax))
                        }
                        Text("Scheduling gaps measure main-thread availability. Layout precedes presentation. Markdown measures view preparation. HTTP time includes model work.")
                            .font(.caption).foregroundStyle(.secondary)
                        Divider()
                        Text("Activity").font(.headline)
                        ForEach(run.steps.indices, id: \.self) { i in
                            let step = run.steps[i]
                            HStack {
                                Label(step.work.rawValue.capitalized, systemImage: step.failed ? "exclamationmark.circle" : "circle.fill")
                                Spacer()
                                Text(step.duration.map { ms($0 * 1000) } ?? "Active")
                            }
                        }
                    }.monospacedDigit().padding(24)
                }
            } else {
                ContentUnavailableView("Send a message on this Mac", systemImage: "waveform.path.ecg",
                    description: Text("The next reply will appear here. No message text is collected."))
            }
        }
    }
}
#endif
