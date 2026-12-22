import SwiftUI

struct ExplorationControls: View {
    @Environment(\.tensorTheme) private var ui
    @Bindable var studio: StudioController
    var body: some View {
        VStack(alignment: .leading, spacing: ui.layout.gap) {
            Picker("Depth", selection: Binding(get: { studio.limits.depth }, set: { studio.depth($0) }))
            {
                ForEach(SearchDepth.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented)
            Text(description).font(.caption).foregroundStyle(.secondary)
            if studio.options.method == .portfolio && studio.options.planner?.compares == true {
                Picker(
                    "Controlled comparison",
                    selection: Binding(
                        get: { studio.options.comparisons }, set: { studio.options.comparison = $0 })
                ) {
                    ForEach(ComparisonMode.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode)
                    }
                }.controlSize(.small)
                Text(comparisonNote).font(.caption).foregroundStyle(.secondary)
            }
            if studio.limits.depth == .custom {
                Stepper(
                    "Pilot budget · \(studio.options.budget)", value: $studio.options.budget, in: 2...128
                )
                Stepper(
                    "Finalists · \(studio.options.finalists)", value: $studio.options.finalists,
                    in: 1...3)
            }
            DisclosureGroup("Resource limits") {
                VStack(alignment: .leading, spacing: ui.layout.gap) {
                    Stepper(
                        studio.limits.minutes == 0
                            ? "No time limit" : "Search for up to \(studio.limits.minutes) min",
                        value: $studio.limits.minutes, in: 0...1440, step: 5)
                    Text(
                        "Stops new pilots after at least two. Screening questions have individual time limits. Protected checks run to completion."
                    ).font(.caption).foregroundStyle(.secondary)
                    Toggle("Stop exploring on diminishing returns", isOn: $studio.limits.pivotOnPlateau)
                    if studio.limits.pivotOnPlateau && studio.options.method == .portfolio {
                        Toggle(
                            "Check timing predictions before stopping",
                            isOn: Binding(
                                get: { studio.options.planner?.checksTiming == true },
                                set: { studio.options.planner = $0 ? .controlledGuarded : .controlled }))
                        Text(
                            "If recent timings are hard to predict, keep exploring within your budget. This can take longer."
                        )
                        .font(.caption).foregroundStyle(.secondary)
                    }
                    if studio.options.supported.contains(where: { $0.costClass == .build }) {
                        Toggle(
                            "Allow separate weight and draft builds", isOn: $studio.limits.permitEdits
                        ).disabled(!studio.hasInputs)
                        if !studio.hasInputs {
                            Text("Calibration inputs unavailable. Runtime tuning is available.").font(
                                .caption
                            ).foregroundStyle(.secondary)
                        }
                    }
                }.toggleStyle(PrecisionSwitch()).controlSize(.small).padding(.top, 8)
            }
        }.padding(ui.layout.inset)
    }
    private var comparisonNote: String {
        switch studio.options.comparisons {
        case .off: return "Keep the original shortlist without extra trials."
        case .automatic:
            return
                "Check a contested slot when time allows. Both profiles answer eight fresh questions in each order, up to 32 extra replies."
        case .always:
            return
                "Request both orders even for a clear lead. Without an alternate, compare against the starting profile for diagnosis. Power and time limits still apply."
        }
    }
    private var description: String {
        let count = studio.options.finalists
        let prefix =
            studio.limits.depth == .quick
            ? "Start with runtime settings." : "Prioritize useful gains per second."
        return
            "\(prefix) Up to \(studio.options.budget) pilots and \(count) \(count==1 ? "finalist":"finalists")."
    }
}

struct StudyInsights: View {
    @Environment(\.tensorTheme) private var ui
    let review: StudyReview
    let agent: Bool
    private func seconds(_ n: Double) -> String {
        n.formatted(.number.precision(.fractionLength(1))) + " s"
    }
    var body: some View {
        SettingsGroup(
            "Experiment cost",
            note: agent ? "Export an agent brief for a focused review." : review.nextAction
        ) {
            VStack(alignment: .leading, spacing: ui.layout.gap) {
                HStack {
                    Text(review.stop.rawValue).fontWeight(.medium)
                    Spacer()
                    Text("\(review.reused) warm starts").foregroundStyle(.secondary)
                }
                GeometryReader { geo in
                    let scale = geo.size.width / max(0.001, review.requests + review.preparation)
                    HStack(spacing: 0) {
                        ui.accent.frame(width: scale * review.requests)
                        Color.secondary.opacity(0.28)
                    }.clipShape(Capsule())
                }.frame(height: 7).accessibilityHidden(true)
                HStack {
                    Label("Replies  " + seconds(review.requests), systemImage: "circle.fill")
                        .foregroundStyle(ui.accent)
                    Spacer()
                    Text("Preparation  " + seconds(review.preparation)).foregroundStyle(.secondary)
                }.monospacedDigit().font(.caption)
                if let test = review.controlled { ComparisonEvidence(test: test) }
                if let info = review.signals {
                    DisclosureGroup("Screening evidence") {
                        VStack(alignment: .leading, spacing: ui.layout.tight) {
                            LabeledContent(
                                "Questions with mixed results",
                                value: "\(info.separating) of \(info.probes)")
                            LabeledContent(
                                "All correct · all missed", value: "\(info.saturated) · \(info.floor)")
                            if let n = info.repeatedPairs, n > 0, let changed = info.changedAnswers {
                                LabeledContent(
                                    "Changed correctness on repeat", value: "\(changed) of \(n)")
                            }
                            LabeledContent("Timeouts or output limits", value: String(info.capped))
                            LabeledContent("90th percentile response", value: seconds(info.p90Seconds))
                            if let value = info.firstReasoning {
                                LabeledContent("Median first reasoning", value: seconds(value))
                            }
                            if let value = info.firstContent {
                                LabeledContent("Median first engine text", value: seconds(value))
                            }
                            if let value = info.p90Gap {
                                LabeledContent(
                                    "90th percentile longest stream gap", value: seconds(value))
                            }
                            if let value = info.cacheFraction {
                                LabeledContent(
                                    "Input tokens from cache", value: value.formatted(.percent))
                            }
                            if let value = info.reasoningFraction {
                                LabeledContent(
                                    "Reasoning share of output", value: value.formatted(.percent))
                            }
                            if info.measured > 0 {
                                LabeledContent(
                                    "Requests with a reasoning budget",
                                    value: "\(info.applied) of \(info.measured)")
                            }
                            Text(
                                "Screening only. Each question needs two uncapped results. Mixed answers can reflect repeat variation. Missing telemetry is omitted."
                            ).foregroundStyle(.secondary)
                        }.font(.caption.monospacedDigit()).padding(.vertical, ui.layout.tight)
                    }
                }
                DisclosureGroup("Breakdown") {
                    VStack(spacing: ui.layout.tight) {
                        LabeledContent("Build and verification", value: seconds(review.build))
                        LabeledContent("Activation", value: seconds(review.activation))
                        LabeledContent("Measured replies", value: review.measuredReplies.formatted())
                        if let validation = review.validatedAtSeconds {
                            LabeledContent("Validated after", value: seconds(validation))
                        }
                        LabeledContent("Warm-up", value: seconds(review.warmup))
                        LabeledContent(
                            "Pilot replies with tool failures", value: seconds(review.retryWait))
                        if let early = review.firstScreenGain {
                            LabeledContent("First pilot gain", value: seconds(early))
                        }
                        LabeledContent(
                            "Historical settings",
                            value: "\(review.historyCount) · \(review.repeatCount) repeats")
                        LabeledContent(
                            "Inactive combinations filtered",
                            value: (review.rawSpace - review.activeSpace).formatted())
                    }.font(.caption.monospacedDigit()).padding(.vertical, 5)
                }
                DisclosureGroup("How the search adapted") {
                    VStack(alignment: .leading, spacing: ui.layout.tight) {
                        ForEach(review.strategies, id: \.strategy) { s in
                            LabeledContent(
                                s.strategy.rawValue,
                                value: "\(s.improvements)/\(s.attempts) gains · " + seconds(s.seconds))
                        }
                        Text(
                            "Gains compare first-round utility with the starting pilot at equal or better accuracy."
                        ).foregroundStyle(.secondary)
                        ForEach(review.effects, id: \.setting) { e in
                            LabeledContent(
                                e.setting,
                                value: String(
                                    format: "%d pilot pairs · %.1f pt absolute gap", e.pairs,
                                    e.medianAbsolutePoints))
                        }
                    }.font(.caption.monospacedDigit()).padding(.vertical, 5)
                }
            }.padding(ui.layout.inset)
        }
    }
}

struct TrialDiagnostics: View {
    let row: StudioRow
    let review: StudyReview?
    var body: some View {
        if let timing = row.execution {
            Text(
                String(
                    format: "%.1f s build · %.1f s activation · %.1f s warm-up", timing.build,
                    timing.activation, timing.warmup))
        }
        if let b = row.job.proposal?.proposal {
            Text(
                "Estimated \(b.predictedSeconds) s · "
                    + (b.costClass == .request
                        ? "Request change" : b.costClass == .build ? "New artifact" : "Engine switch"))
            if let a = review?.diagnostics.first(where: { $0.index == row.job.index })?.assessment {
                Text("Observed · " + a.bottleneck.rawValue).fontWeight(.medium)
                ForEach(a.checks, id: \.test) { c in Text(c.test + " · " + c.evidence) }
            }
        }
        if row.job.stage == .pilot,
            let pair = review?.diagnostics.first(where: { $0.index == row.job.index })?.paired
        {
            Text(
                String(
                    format: "Pilot vs starting profile · %+.2f pt [%+.2f, %+.2f]", pair.utility.median,
                    pair.utility.lower, pair.utility.upper))
            Text(
                String(
                    format: "Paired time · %+.1f%% [%+.1f, %+.1f] · %d gained · %d lost",
                    pair.timePercent.median, pair.timePercent.lower, pair.timePercent.upper, pair.gains,
                    pair.losses))
            Text("Single order. These ranges are exploratory.").foregroundStyle(.secondary)
        }
        let traces = row.result.samples.compactMap(\.trace)
        if !traces.isEmpty {
            Text(
                String(
                    format: "Engine %.2f s · tools %.2f s · %d calls",
                    traces.reduce(0) { $0 + $1.engineSeconds }, traces.reduce(0) { $0 + $1.toolSeconds },
                    traces.reduce(0) { $0 + $1.calls }))
        }
    }
}
