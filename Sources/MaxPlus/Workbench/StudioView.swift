import SwiftUI

struct StudioView: View {
    @Environment(Workspace.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var advanced = false
    @State private var history = false
    let resume: (Campaign) -> Void
    let apply: (Trial) -> Void
    private var studio: StudioController { store.lab.studio }
    var body: some View {
        @Bindable var controller = studio
        SettingsList {
            Picker("Workspace", selection: $controller.showSession) {
                Text("Configure").tag(false)
                Text("Experiments").tag(true)
            }.pickerStyle(.segmented).labelsHidden().disabled(store.lab.running)
            if let message = studio.message { Text(message).font(.callout).foregroundStyle(.secondary) }
            if studio.showSession {
                experiments
            } else {
                CampaignSetup(advanced: $advanced)
            }
        }
        .animation(reduce ? nil : Motion.reveal, value: studio.showSession)
        .task { await studio.refresh() }
        .task(id: studio.options.source.id) { await studio.discover(store.engine.root) }
    }

    @ViewBuilder private var experiments: some View {
        if !store.lab.running {
            SettingsGroup(
                "Local history",
                note:
                    "Only completed screening measurements guide future searches. Resume rechecks the controls."
            ) {
                if studio.recent.isEmpty {
                    Text("Your first experiment will appear here.").foregroundStyle(.secondary).padding(
                        12)
                }
                ForEach(studio.recent.prefix(history ? 12 : 3)) { run in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(run.plan.options.source.title).fontWeight(.medium)
                            Text(
                                "\(run.date.formatted(date:.abbreviated,time:.shortened)) · \(run.measured.count) pilots"
                            ).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(run.finished ? "View" : "Resume…") {
                            if run.finished { Task { await studio.inspect(run) } } else { resume(run) }
                        }
                    }.padding(12)
                }
                if studio.recent.count > 3 {
                    Button(history ? "Show fewer" : "More runs") { history.toggle() }.padding(10)
                }
            }
        }
        if let run = studio.current {
            if let p = run.plan.options.research {
                Text("Research · \(p.title) · \(p.id.prefix(12))").font(.callout)
            }
            StudioResults(run: run, report: studio.report, apply: apply)
            if run.finished {
                HStack {
                    Button("Export run…") { studio.export(false) }
                    Button("Export agent brief…") { studio.export(true) }
                }
            }
        } else if store.lab.running {
            ProgressView(store.lab.status)
        }
    }
}
