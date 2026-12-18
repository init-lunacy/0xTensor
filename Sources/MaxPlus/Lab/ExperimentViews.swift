import SwiftUI

struct ExperimentEditor: View {
    @Environment(Workspace.self) private var store
    @State private var section = 0
    var body: some View {
        @Bindable var lab = store.lab
        VStack(spacing: 0) {
            Picker("Compare", selection: $section) {
                Text("Goals").tag(0)
                Text("Candidates").tag(1)
                Text("Test set").tag(2)
            }.labelsHidden().pickerStyle(.segmented).padding(.horizontal, 20).padding(.vertical, 12)
            Form {
                if section == 2 {
                    Section("Test set") {
                        Picker("Questions", selection: $lab.plan.corpus) {
                            ForEach(Corpus.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        Stepper(
                            "Passes · \(lab.plan.repetitions)", value: $lab.plan.repetitions, in: 1...3)
                        Text(
                            "Quick is a smoke test. Use Broader to check different questions after tuning. Higher effort can take minutes per question."
                        ).font(.callout).foregroundStyle(.secondary)
                    }
                    Section("Run summary") {
                        LabeledContent(
                            "Weights", value: lab.plan.weights.map(\.label).joined(separator: ", "))
                        LabeledContent(
                            "Thinking", value: lab.plan.efforts.map(\.label).joined(separator: ", "))
                        LabeledContent(
                            "Runtime", value: lab.plan.runtimes.map(\.label).joined(separator: ", "))
                        LabeledContent(
                            "KV cache",
                            value: lab.plan.formats.map { $0 ? "NVFP4" : "INT8" }.joined(separator: ", ")
                        )
                    }
                    Button("Reset comparison") { lab.plan = Experiment() }
                }
                if section == 0 {
                    Section("Minimum requirements") {
                        Stepper(
                            "Accuracy ≥ \(lab.plan.minimumAccuracy)%", value: $lab.plan.minimumAccuracy,
                            in: 0...100, step: 1)
                        Stepper(
                            "Engine peak ≤ \(lab.plan.maximumGiB) GiB", value: $lab.plan.maximumGiB,
                            in: 12...32)
                    }
                    Section("Scoring priorities") {
                        Priority(label: "Accuracy", value: $lab.plan.quality)
                        Priority(label: "Completion time", value: $lab.plan.latency)
                        Priority(label: "First text", value: $lab.plan.firstText)
                        Priority(
                            label: "Decode rate",
                            value: Binding(
                                get: { lab.plan.throughput ?? 0 }, set: { lab.plan.throughput = $0 }))
                        Priority(label: "Memory", value: $lab.plan.memory)
                        Text(
                            "Zero ignores a metric. Decode rate uses available engine readings. A positive weight excludes candidates with no rate readings."
                        ).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if section == 1 {
                    Section("Thinking") {
                        ForEach(Effort.allCases) { item in
                            Toggle(item.label, isOn: membership(item, $lab.plan.efforts))
                        }
                    }
                    Section("Weights") {
                        ForEach(Weights.allCases) { item in
                            Toggle(
                                item.label
                                    + (item.custom && !item.available(store.engine.root)
                                        ? " · Build" : ""),
                                isOn: membership(item, $lab.plan.weights))
                        }
                    }
                    Section("Engine") {
                        ForEach(RuntimeChoice.allCases) { item in
                            Toggle(item.label, isOn: membership(item, $lab.plan.runtimes))
                        }
                    }
                    Section("KV cache") {
                        Toggle("INT8", isOn: membership(false, $lab.plan.formats))
                        Toggle("NVFP4", isOn: membership(true, $lab.plan.formats))
                    }
                }
            }.formStyle(.grouped).id(section)
        }
    }
    private func membership<T: Hashable>(_ item: T, _ selection: Binding<[T]>) -> Binding<Bool> {
        Binding(
            get: { selection.wrappedValue.contains(item) },
            set: { flag in
                if flag && !selection.wrappedValue.contains(item) { selection.wrappedValue.append(item) }
                if !flag { selection.wrappedValue.removeAll { $0 == item } }
            })
    }
}
private struct Priority: View {
    var label: String
    @Binding var value: Int
    var body: some View {
        HStack {
            Text(label).frame(width: 120, alignment: .leading)
            Slider(
                value: Binding(get: { Double(value) }, set: { value = Int($0) }), in: 0...100, step: 5
            ).tint(.iris)
                .accessibilityLabel(label)
            Text("\(value)").monospacedDigit().frame(width: 32, alignment: .trailing)
        }
    }
}
struct Scoreboard: View {
    @Environment(Workspace.self) var store
    let choose: (Trial) -> Void
    var body: some View {
        let lab = store.lab
        if lab.running && lab.report == nil {
            VStack(spacing: 14) {
                Bloom(size: 52, active: true)
                Text("Measuring the first profile").font(.title3.weight(.semibold))
                Text("Results appear after the first profile finishes.").foregroundStyle(.secondary)
            }
        } else if let run = lab.report {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !lab.running && lab.recent.count > 1 {
                        HStack {
                            Text(run.automatic == nil ? "Manual comparison" : "Auto Tune").font(
                                .headline)
                            Spacer()
                            Menu("Recent runs") {
                                ForEach(lab.recent, id: \.date) { item in
                                    Button(
                                        (item.automatic?.options.depth.label ?? "Manual") + " · "
                                            + item.plan.corpus.label + " · "
                                            + item.date.formatted(date: .abbreviated, time: .standard)
                                    ) {
                                        lab.show(item)
                                    }
                                }
                            }.fixedSize()
                        }
                    }
                    if let winner = run.winner {
                        HStack {
                            VStack(alignment: .leading, spacing: 5) {
                                Label(
                                    run.automatic == nil
                                        ? "Best measured score"
                                        : (winner.trial == AutoSelection.baseline
                                            ? "Keep baseline" : "Recommended after full test"),
                                    systemImage: "checkmark.seal.fill"
                                ).font(
                                    .callout
                                ).foregroundStyle(Color.iris)
                                Text(winner.trial.label).font(.title3.bold())
                                Text(winner.trial.profile.engineLabel).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if winner.trial.profile == store.engine.profile
                                && winner.trial.effort == store.effort && store.engine.online
                            {
                                Label("Active", systemImage: "checkmark.circle").font(.callout)
                                    .foregroundStyle(Color.iris)
                            } else {
                                Button("Use winner…") { choose(winner.trial) }.disabled(
                                    lab.running || store.busy)
                            }
                        }.padding(15).background(Color.iris.opacity(0.08), in: .rect(cornerRadius: 14))
                    }
                    Text(
                        run.plan.corpus.label + " · \(run.plan.repetitions) "
                            + (run.plan.repetitions == 1 ? "pass" : "passes") + " · "
                            + run.date.formatted(date: .abbreviated, time: .shortened)
                    ).foregroundStyle(.secondary)
                    if let evidence = run.automatic {
                        if let source = evidence.screeningSource {
                            Label(
                                "Screening resumed from \(source.formatted())",
                                systemImage: "arrow.triangle.2.circlepath"
                            )
                            .font(.caption).foregroundStyle(.secondary)
                        }
                        if run.finished { AutoComparison(run: run) }
                        if evidence.options.depth == .discovery {
                            if run.finished, let review = try? SearchReview(evidence, plan: run.plan) {
                                SearchSummary(run: run, review: review, history: lab.recent)
                            }
                            DiscoveryLedger(evidence: evidence, plan: run.plan)
                        }
                        PilotSummary(evidence: evidence, shortlist: run.plan.trials)
                        Text(
                            "Finalists must match baseline accuracy and improve the weighted score. Equal accuracy requires a 3% reduction in total time."
                        ).font(.caption).foregroundStyle(.secondary)
                    }
                    if run.finished && run.winner == nil {
                        Label(
                            "No candidate met every requirement.", systemImage: "exclamationmark.circle"
                        ).foregroundStyle(.orange)
                    }
                    if run.results.isEmpty && lab.running {
                        ProgressView(lab.status).controlSize(.small)
                    }
                    ForEach(run.results) { result in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(result.trial.label).fontWeight(.semibold)
                                Spacer()
                                if let score = run.automatic == nil
                                    ? result.score(run.plan)
                                    : AutoSelection.points(result, plan: run.plan)
                                {
                                    Text(String(format: "%.2f pts", score)).foregroundStyle(Color.iris)
                                } else {
                                    Text("Outside limits").foregroundStyle(.orange)
                                }
                            }
                            Text(result.trial.profile.engineLabel).font(.caption).foregroundStyle(
                                .secondary)
                            Text(
                                String(
                                    format: "%.2f s total · %.1f%% correct", result.total,
                                    result.accuracy * 100)
                            ).monospacedDigit()
                            ProgressView(value: result.accuracy).tint(.iris)
                            Text(
                                String(
                                    format:
                                        "%d/%d correct   ·   %.2f s median   ·   %.2f s first text   ·   %.2f GiB peak",
                                    result.hits, result.samples.count, result.median, result.first,
                                    result.peak)
                            ).font(.callout.monospacedDigit())
                            if !result.speeds.isEmpty {
                                Text(
                                    String(
                                        format: "%.1f tok/s median · %d of %d rates reported",
                                        TrialResult.middle(result.speeds), result.speeds.count,
                                        result.samples.count)
                                ).font(.caption).foregroundStyle(.secondary)
                            }
                            let unanswered = result.samples.filter { $0.emptyAnswer == true }.count
                            if unanswered > 0 {
                                Text("Empty replies counted as misses · \(unanswered)").font(.caption)
                                    .foregroundStyle(.orange)
                            }
                            let misses = result.samples.filter { !$0.correct }.map(\.prompt)
                            if !misses.isEmpty {
                                Text("Missed " + misses.joined(separator: ", ")).font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Divider()
                    }
                    if !run.finished {
                        Text("Partial measurements cannot select a winner.").foregroundStyle(.secondary)
                    }
                    Text(
                        "Times include tools and request checks after warm-up. Peak is the engine session’s high-water mark. Repeated questions can benefit from cache reuse."
                    ).font(.callout).foregroundStyle(.secondary)
                    Button("Export results…") { lab.exportPlan(true) }
                }.padding(20)
            }
        } else {
            ContentUnavailableView(
                "No measurements yet", systemImage: "chart.bar",
                description: Text("Choose Optimize to compare configurations on this Mac."))
        }
    }
}
