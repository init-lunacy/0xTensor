import SwiftUI

extension ProfileProof {
    var confirmation: String {
        "\(goal.rawValue) against your current profile and effort. Up to \(replyLimit) measured replies, \(warmups) warm-ups and \(warmups + 1) engine starts including restoration. Confirmation uses 106 questions twice per profile, with fresh opening and closing controls. Leave chats idle. Only measurement records are saved. No weight edits or automatic switch."
    }
}

struct GuidedStudio: View {
    @Environment(Workspace.self) private var store
    @Environment(\.tensorTheme) private var ui
    @State private var goal = ProfileProof.Goal.completion
    @State private var explore = false
    @State private var threshold = 3
    let tune: (TuneIntent) -> Void
    let compare: (ProfileProof) -> Void
    let revert, advanced: () -> Void
    private var lab: OptimizationLab { store.lab }
    private var studio: StudioController { lab.studio }
    private var trial: Trial { Trial(profile: store.engine.profile, effort: store.effort) }
    private var available: Bool {
        store.engine.owns && store.engine.online && !store.engine.proofSession && !store.busy &&
        !store.live.active && !store.voice.active && !store.catalog.switching && !lab.running
    }

    var body: some View {
        SettingsList {
            ModelIdentityView(placement: .header)
            if (try? TuneIntent(baseline: trial, preferences: .init())) != nil {
                AutoTuneSettings(trial: trial, available: available, start: tune)
            }
            SettingsGroup("Quick checks", note: available ? "No model changes. Your chats stay private." : "Use an idle model running in this app to start a check.") {
                VStack(alignment: .leading, spacing: ui.layout.gap) {
                    LabeledContent("Effort", value: trial.effort.label)
                    LabeledContent("Engine", value: trial.profile.engineLabel)
                    Text("Measure warm replies, a follow-up and a change of context. Or check whether a chart updates after a correction.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Check this Mac") { studio.diagnose(store) }.buttonStyle(PrimaryAction())
                        Button("Test a chart") { studio.diagnose(store, chart: true) }
                    }.disabled(!available)
                    Text("Local check · up to 4 replies + warm-up     Chart · 2 replies")
                        .font(.caption).foregroundStyle(.secondary)
                    if let data = studio.diagnostic, data.trial == trial {
                        diagnostic(data)
                    }
                    if let (tested, chart) = studio.assistantResult, tested == trial {
                        Label(chart.passed ? "Chart and correction passed" : "Check the chart result",
                              systemImage: chart.passed ? "checkmark.circle" : "exclamationmark.circle")
                        Text("Original · \(chart.first.rawValue)    Correction · \(chart.correction.rawValue)")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }.padding(ui.layout.inset)
            }
            if let proof = try? ProfileProof(baseline: trial, goal: goal, minimumGain: threshold, explore: explore) {
                DisclosureGroup("Previous optimizer · comparison") { comparison(proof) }
            } else {
                SettingsGroup("Max Plus challenge", note: "Auto Tune supports original Max Plus, GGUF and MLX-LM. Autopilot keeps the original protected challenge available.") {
                    VStack(alignment: .leading, spacing: ui.layout.gap) {
                        Text("Compare engine settings against Max Plus without editing the model.")
                        Label("Protect the original 14 questions and required tools on both passes.", systemImage: "checkmark.shield")
                            .font(.callout).foregroundStyle(.secondary)
                        Button("Review challenge settings", action: advanced)
                    }.padding(ui.layout.inset)
                }
            }
            if lab.canRevert { Button("Revert previous switch…", action: revert) }
        }
    }

    private func diagnostic(_ data: MacDiagnostic) -> some View {
        VStack(alignment: .leading, spacing: ui.layout.small) {
            Divider()
            ForEach(data.samples, id: \.name) { row in
                LabeledContent(row.name) {
                    Text((row.first.map { String(format: "%.0f ms first · ", $0 * 1000) } ?? "First unavailable · ")
                         + String(format: "%.2f s", row.elapsed))
                }
            }
            Text(String(format: "%.2f GiB resident · pressure %@", data.footprint, data.pressure))
                .foregroundStyle(.secondary)
            Text(data.advice).fixedSize(horizontal: false, vertical: true)
        }.font(.callout).monospacedDigit()
    }

    private func comparison(_ proof: ProfileProof) -> some View {
        @Bindable var studio = studio
        @Bindable var lab = lab
        return SettingsGroup("Compare one change", note: "Each candidate faces the same eight questions. Only one can advance. Losing a previously correct answer blocks the switch.") {
            VStack(alignment: .leading, spacing: ui.layout.gap) {
                Picker("Optimize for", selection: $goal) {
                    ForEach(ProfileProof.Goal.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                Toggle("Screen every supported value for this setting", isOn: $explore)
                ForEach(proof.candidates) { item in
                    Label(item.profile.deployment?.details ?? item.label, systemImage: "arrow.turn.down.right")
                        .font(.callout)
                }
                Divider()
                Stepper("Minimum improvement · \(threshold)%", value: $threshold, in: 3...30)
                Toggle("Additional accuracy floor", isOn: $studio.options.strictFloor)
                if studio.options.strictFloor {
                    Stepper("Accuracy · \(lab.plan.minimumAccuracy)%", value: $lab.plan.minimumAccuracy, in: 0...100)
                } else {
                    Text("No additional accuracy floor. Every previously correct answer stays protected.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Stepper("Memory limit · \(min(22, lab.plan.maximumGiB)) GiB", value: $lab.plan.maximumGiB, in: 12...22)
                Text("Up to \(proof.replyLimit) replies + \(proof.warmups) warm-ups · Engine restarts · No weight edits")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Compare with current…") { compare(proof) }.buttonStyle(PrimaryAction()).disabled(!available)
            }.padding(ui.layout.inset)
        }
    }
}

struct ProofReview: View {
    @Environment(Workspace.self) private var store
    let proof: ProfileProof
    let run: Campaign
    let report: CampaignReport?
    let apply: (Trial) -> Void

    var body: some View {
        Text(proof.goal.rawValue + " · " + proof.baseline.effort.label).font(.headline)
        Text(proof.baseline.profile.deployment?.details ?? proof.baseline.label)
        if let result = report?.proofResult {
            Label(result.outcome.rawValue, systemImage: result.outcome == .improved ? "checkmark.shield" : "info.circle")
                .font(.title3.weight(.medium))
            Text(result.reason).fixedSize(horizontal: false, vertical: true)
            if let threshold = result.threshold {
                Text(String(format: "Minimum gain after screening noise · %.1f%%", threshold * 100))
            }
            ForEach(result.effects.indices, id: \.self) { i in
                let effect = result.effects[i]
                DisclosureGroup {
                    Text(String(format: "95%% paired gain · %+.1f%% to %+.1f%%", effect.lower * 100, effect.upper * 100))
                    Text(String(format: "Completion cost upper bound · %+.1f%%", effect.completionCostUpper * 100))
                    Text("\(effect.gained.count) gained · \(effect.lost.count) lost")
                    ForEach(effect.lost, id: \.self) { Text("Lost · " + $0).font(.caption) }
                    ForEach(effect.gained, id: \.self) { Text("Gained · " + $0).font(.caption) }
                } label: {
                    LabeledContent(i == 0 ? "Opening control" : "Closing control",
                                   value: String(format: "%.3f → %.3f s", effect.reference, effect.candidate))
                }.monospacedDigit()
            }
            let setup = run.rows.reduce(0.0) { $0 + $1.setupSeconds }
            let total = run.rows.reduce(setup) { $0 + $1.result.total }
            Text(String(format: "%.1f s measured · %.1f s setup included", total, setup))
            if result.outcome == .improved, proof.goal == .completion,
               let saving = result.effects.map({ $0.reference * $0.lower }).min(), saving > 0 {
                Text("Estimated break-even · \(ceil(total / saving).formatted()) similar replies")
            }
            Text("Warm replies · This session only · Matched questions in two orders")
                .font(.caption).foregroundStyle(.secondary)
            if let winner = report?.winner {
                Text(winner.profile.deployment?.details ?? winner.label)
                if store.engine.online, store.engine.owns, !store.engine.proofSession,
                   winner == Trial(profile: store.engine.profile, effort: store.effort) {
                    Label("Currently active", systemImage: "checkmark.circle")
                } else if proof.baseline == Trial(profile: store.engine.profile, effort: store.effort) {
                    Button("Apply verified profile…") { apply(winner) }.buttonStyle(PrimaryAction())
                } else {
                    Text("The reference changed. Recheck before switching.")
                }
            }
        } else {
            Text("Screen first · Confirm once · Restore your current profile")
        }
    }
}
