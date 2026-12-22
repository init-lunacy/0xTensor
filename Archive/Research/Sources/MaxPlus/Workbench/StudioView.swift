import SwiftUI

struct StudioView: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) private var store
    @State private var advanced = false
    @State private var history = false
    let historyOnly: Bool
    let resume: (Campaign) -> Void
    let apply: (UUID, Trial) -> Void
    let repeatTune: (TuneIntent) -> Void
    private var studio: StudioController { store.lab.studio }
    var body: some View {
        @Bindable var controller = studio
        SettingsList {
            if !historyOnly { Picker("Workspace", selection: $controller.showSession) {
                Text("Configure").tag(false)
                Text("Experiments").tag(true)
            }.pickerStyle(.segmented).labelsHidden().disabled(store.lab.running) }
            if let message = studio.message { Text(message).font(.callout).foregroundStyle(.secondary) }
            if historyOnly || studio.showSession {
                experiments
            } else {
                CampaignSetup(advanced: $advanced)
            }
        }
        .animation(ui.motion.reveal, value: studio.showSession)
        .task { await store.catalog.refreshImports(); await studio.refresh() }
        .task(id: studio.options.source.id) { await studio.discover(store.engine.root) }
    }

    @ViewBuilder private var experiments: some View {
        if !store.lab.running {
            if !studio.savedProfiles.isEmpty {
                SettingsGroup("Saved profiles", note: "Review the original evidence before applying.") {
                    ForEach(studio.savedProfiles) { profile in
                        LabeledContent(profile.name) {
                            Button("Review") { Task { await studio.inspect(profile) } }
                        }.padding(ui.layout.inset)
                    }
                }
            }
            SettingsGroup(
                "Local history",
                note:
                    "Auto Tune repeats interrupted comparisons and carries the time already spent."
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
                        if let intent = run.plan.intent {
                            Text(intent.preferences.label).font(.caption).foregroundStyle(.secondary)
                        } else if let proof = run.plan.proof {
                            Text(proof.goal.rawValue).font(.caption).foregroundStyle(.secondary)
                        }
                        Button(run.finished ? "View" : "Resume…") {
                            if run.finished { Task { await studio.inspect(run) } } else { resume(run) }
                        }
                    }.padding(ui.layout.inset)
                }
                if studio.recent.count > 3 {
                    Button(history ? "Show fewer" : "More runs") { history.toggle() }.padding(ui.layout.gap)
                }
            }
        }
        if let run = studio.current {
            if let p = run.plan.options.research {
                Text("Research · \(p.title) · \(p.id.prefix(12))").font(.callout)
            }
            StudioResults(run: run, report: studio.report, apply: { apply(run.id, $0) })
            if let intent = run.plan.intent, run.finished, !store.lab.running {
                Button("Repeat this comparison…") { repeatTune(intent) }
            }
            if run.finished && studio.report != nil {
                HStack {
                    Button("Export run…") { studio.export(false) }
                    if !run.plan.isComparison { Button("Export agent brief…") { studio.export(true) } }
                }
            }
        } else if store.lab.running {
            ProgressView(store.lab.status)
        }
    }
}
