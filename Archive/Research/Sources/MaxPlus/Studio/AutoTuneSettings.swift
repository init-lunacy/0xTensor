import SwiftUI

struct AutoTuneSettings: View {
    @Environment(Workspace.self) private var store
    @Environment(\.tensorTheme) private var ui
    let trial: Trial
    let available: Bool
    let start: (TuneIntent) -> Void
    private var studio: StudioController { store.lab.studio }

    var body: some View {
        @Bindable var studio = studio
        let p = studio.preferences
        SettingsGroup("Auto Tune", note: trial.profile == Profile() ? "Studio 106 · Fresh Splash processes · Prefix reuse measured" : "Studio 106 · Warm independent requests · Prefix reuse off") {
            VStack(alignment: .leading, spacing: ui.layout.gap) {
                HStack {
                    Text(p.label).font(.headline)
                    Spacer()
                    Menu("Start from") {
                        Button("Faster replies") { priorities(100,0,0,0) }
                        Button("First text") { priorities(0,100,0,0) }
                        Button("Balanced") { priorities(40,20,40,0) }
                        Button("Completion and first text") { priorities(50,50,0,0) }
                        Button("Accuracy with speed") { priorities(20,0,80,0) }
                        Button("Accuracy") { priorities(0,0,100,0) }
                        Button("Lower launch peak") { priorities(0,0,0,100) }
                    }.fixedSize()
                }
                priority("Completion", $studio.preferences.completion)
                priority("First text", $studio.preferences.firstText)
                priority("Accuracy", $studio.preferences.quality)
                priority("Memory", $studio.preferences.memory)
                Text("One unit is 10% faster completion, 20% earlier text, 1 accuracy point or 10% less peak memory.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if p.weights.filter({ $0 > 0 }).count > 1 {
                    let example = (Double(p.completion) * 2 - Double(p.quality) * 200 / 106) / Double(p.weights.reduce(0,+))
                    Text("Example · 20% faster with two new misses on 106 questions. " +
                         (p.lossPoints < 2 ? "Blocked by your accuracy limit." : String(format: "%+.2f units before other checks.", example)))
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                DisclosureGroup("Limits · \(p.lossPoints * 106 / 100) new misses per pass · \(p.maximumGiB) GiB") {
                    VStack(alignment: .leading, spacing: ui.layout.small) {
                        Stepper("New misses · \(p.lossPoints) percentage points", value: $studio.preferences.lossPoints, in: 0...100)
                        Text("Original 14 and tool successes always stay protected. A new hit never cancels a miss.")
                            .font(.caption).foregroundStyle(.secondary)
                        Stepper("Accuracy floor · \(p.accuracyFloor)%", value: $studio.preferences.accuracyFloor, in: 0...100)
                        Stepper("Allow slower completion · \(p.slowdown)%", value: $studio.preferences.slowdown, in: 0...100)
                        Stepper("Memory ceiling · \(p.maximumGiB) GiB", value: $studio.preferences.maximumGiB, in: 12...22)
                        Stepper("Minimum gain · \(p.floor.formatted()) units", value: $studio.preferences.minimumGain, in: 3...30)
                        Text("A strict 0% slowdown can leave otherwise useful results inconclusive. The 95th percentile may increase by at most 5%.")
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(.top, ui.layout.small)
                }
                DisclosureGroup("Search · \(p.minutes == 0 ? "Automatic" : "\(p.minutes) min")") {
                    VStack(alignment: .leading, spacing: ui.layout.small) {
                        Toggle("Explore all supported values", isOn: $studio.preferences.explore)
                        if trial.profile == Profile() {
                            Text("Hold routing and weights fixed. Compare verification rows, KV format and GPU share.")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Picker("Also try routing", selection: $studio.preferences.alternateRoute) {
                                Text("Keep current").tag(nil as Routing?)
                                ForEach(Routing.allCases.filter { $0 != .standard && $0 != trial.profile.routing }) { item in
                                    Text(item.label).tag(Optional(item))
                                }
                            }
                        }
                        Stepper(p.minutes == 0 ? "Automatic · bounded by replies" : "\(p.minutes) minutes · plus cleanup",
                                value: $studio.preferences.minutes, in: 0...1440, step: 5)
                        Text("Energy and concurrent serving need additional instruments. Memory comparisons launch each finalist and control twice, including warm-up.")
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(.top, ui.layout.small)
                }
                if let intent = try? TuneIntent(baseline: trial, preferences: p) {
                    DisclosureGroup("\(intent.candidates.count) alternatives · Up to \(intent.replyLimit) replies + \(intent.warmups) warm-ups") {
                        ForEach(intent.candidates) { item in
                            Text(item.profile.engineLabel + " · " + item.profile.routing.label)
                                .font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if TuneCalibration.supports(p, calibration: intent.calibration) {
                        Text("Applying requires two matching runs on this Mac.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Label("Diagnostic only · This combination needs more calibration before it can authorize a switch.", systemImage: "info.circle")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Button("Review Auto Tune…") { start(intent) }.buttonStyle(PrimaryAction()).disabled(!available)
                } else {
                    Text("Set a positive priority and choose a distinct routing policy.").foregroundStyle(.secondary)
                }
            }.padding(ui.layout.inset)
        }
        .onChange(of: trial, initial: true) { _, value in
            if value.profile == Profile() || value.profile.routing == studio.preferences.alternateRoute { studio.preferences.alternateRoute = nil }
        }
    }

    private func priority(_ title: String, _ value: Binding<Int>) -> some View {
        HStack {
            Text(title).frame(width: 90, alignment: .leading)
            Slider(value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) }),
                   in: 0...100).accessibilityLabel(title)
            let bounded = Binding<Int>(get: { value.wrappedValue }, set: { value.wrappedValue = min(100, max(0, $0)) })
            TextField(title, value: bounded, format: .number).frame(width: 45).monospacedDigit()
        }
    }

    private func priorities(_ speed: Int, _ first: Int, _ quality: Int, _ memory: Int) {
        var policy = studio.preferences
        policy.completion = speed
        policy.firstText = first
        policy.quality = quality
        policy.memory = memory
        studio.preferences = policy
    }
}

struct TuneReview: View {
    @Environment(Workspace.self) private var store
    let intent: TuneIntent
    let run: Campaign
    let report: CampaignReport?
    let apply: (Trial) -> Void
    @State private var name = ""
    var body: some View {
        Text("Auto Tune · " + intent.preferences.label).font(.headline)
        Text("Studio 106 · " + intent.scope).foregroundStyle(.secondary)
        Text("Measured \(run.rows.count) of up to \(intent.warmups) blocks · \(run.allInSeconds.formatted(.number.precision(.fractionLength(1)))) s spent")
            .font(.callout).monospacedDigit()
        if let decision = report?.tuning {
            let replicated = store.lab.studio.replicatedRun == run.id
            Label(report?.winner != nil && !replicated ? "Measured gain" : decision.outcome.rawValue,
                  systemImage: replicated ? "checkmark.shield" : "info.circle").font(.title3)
            Text(decision.reason).fixedSize(horizontal: false, vertical: true)
            Text(decision.stop.rawValue + " · \(store.lab.studio.exposures) local confirmations started on this bank")
                .font(.caption).foregroundStyle(.secondary)
            if let estimate = store.lab.studio.previousPilotSeconds {
                Text(String(format: "Estimated repeat screen · %.0f s from earlier compatible blocks", estimate))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let finalist = decision.finalist {
                let trial = intent.trials[finalist]
                Text("Selected #\(finalist) · " + trial.profile.engineLabel + " · " + trial.profile.routing.label)
                    .font(.callout)
            }
            if intent.isSplash {
                SplashMeasurements(rows: run.rows)
            }
            ForEach(decision.screens, id: \.index) { row in
                LabeledContent("Setting #\(row.index)", value: row.score.map { String(format: "%+.2f units", $0) } ?? row.reason)
            }
            ForEach(decision.effects.indices, id: \.self) { i in
                let effect = decision.effects[i]
                let reference = i.isMultiple(of: 2) ? "Opening reference" : "Closing reference"
                DisclosureGroup(intent.reverseLaunch ? "Launch \(i / 2 + 1) · " + reference : reference) {
                    Text(String(format: "Gain %.2f units · task interval %.2f to %.2f", effect.gain, effect.lower, effect.upper))
                    Text(String(format: "Completion cost upper bound %+.2f%%", 100 * effect.completionCostUpper))
                    Text("\(effect.gained.count) gained · \(effect.lost.count) lost")
                    ForEach(effect.lost, id: \.self) { Text("Lost · " + $0) }
                    ForEach(effect.gained, id: \.self) { Text("Gained · " + $0) }
                }.monospacedDigit()
            }
            if let winner = report?.winner {
                Text(winner.profile.engineLabel + " · " + winner.profile.routing.label)
                HStack {
                    TextField("Profile name", text: $name)
                    Button("Save") {
                        Task { await store.lab.studio.saveProfile(name, run: run.id, trial: winner) }
                    }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if !replicated {
                    Text("Repeat this exact run to confirm the gain on this Mac. Applying requires two matching local results.")
                } else if intent.baseline == Trial(profile: store.engine.profile, effort: store.effort) {
                    Button("Apply verified profile…") { apply(winner) }.buttonStyle(PrimaryAction())
                        .disabled(store.lab.running || !store.engine.online || !store.engine.owns)
                } else { Text("The reference changed. Recheck before applying.") }
            }
        } else if let job = try? run.next() {
            Text(job.stage.full ? "Confirming the selected profile against fresh controls" : "Screening setting #\(job.index)")
        }
    }
}

private struct SplashMeasurements: View {
    let rows: [StudioRow]

    var body: some View {
        DisclosureGroup("Splash measurements") {
            ForEach(rows.indices, id: \.self) { i in
                let row = rows[i]
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(i + 1). \(row.job.stage.rawValue) · #\(row.job.index) · " + row.job.trial.profile.engineLabel)
                    Text(String(format: "%.2f s setup · %.2f s replies", row.setupSeconds, row.result.total))
                    if let timing = SplashTiming.total(row.result.samples) {
                        Text(String(format: "%.2f s prompt processing · %.2f s decoding", timing.prefill, timing.decode))
                    } else {
                        Text("Engine phase timing unavailable")
                    }
                    Text(summary(row.result))
                    let retried = row.result.samples.filter { ($0.toolRetries ?? 0) > 0 }
                    if !retried.isEmpty {
                        Text(String(format: "%d of %d replies had failed tool attempts · %.2f s for those entire replies",
                            retried.count, row.result.samples.count, retried.reduce(0) { $0 + $1.seconds }))
                    }
                }
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                .padding(.vertical, 4)
            }
        }
    }

    private func summary(_ result: TrialResult) -> String {
        let samples = result.samples.compactMap(\.splash)
        func sum(_ field: KeyPath<SplashSample, Int>) -> Double {
            samples.reduce(0) { $0 + Double($1[keyPath: field]) }
        }
        let drafts = sum(\.drafted)
        let acceptance = drafts > 0 ? String(format: "%.1f%% draft acceptance", 100 * sum(\.accepted) / drafts) : "No drafts"
        return acceptance + String(format: " · %.1f%% prefix reuse · %.1f tokens/s including tools",
            100 * sum(\.reused) / max(sum(\.prompt), 1), sum(\.decoded) / result.total)
    }
}
