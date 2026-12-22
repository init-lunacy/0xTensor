import SwiftUI

struct StudioResults: View {
    @Environment(\.tensorTheme) private var ui
    let run: Campaign
    let report: CampaignReport?
    let apply: (Trial) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: ui.layout.gap) {
            Text(run.plan.options.source.title).font(.title3.bold())
            Text(
                "\(run.plan.device.chip) · \(run.plan.device.gpuCores) GPU cores · \(run.plan.device.power)"
            ).foregroundStyle(.secondary)
            if let intent = run.plan.intent {
                TuneReview(intent: intent, run: run, report: report, apply: apply)
            } else if let proof = run.plan.proof {
                ProofReview(proof: proof, run: run, report: report, apply: apply)
            } else if let report {
                Label(
                    report.summary,
                    systemImage: report.agentReview
                        ? "person.crop.circle.badge.questionmark"
                        : (report.unstable
                            ? "exclamationmark.triangle"
                            : (run.plan.options.protectedRun ? "checkmark.shield" : "chart.xyaxis.line"))
                )
                .font(.headline).foregroundStyle(ui.accent)
                Text(
                    "\(report.coverage.formatted()) of \(report.total.formatted()) configurations covered · \(report.frontier.count) on the pilot Pareto frontier"
                )
                if let winner = report.winner { Button("Use validated winner…") { apply(winner) } }
                if !report.outstandingAxes.isEmpty {
                    Text("Still available · " + report.outstandingAxes.joined(separator: ", ")).font(
                        .caption
                    ).foregroundStyle(.secondary)
                }
                if !report.persistentMisses.isEmpty {
                    Text("Persistent misses · " + report.persistentMisses.joined(separator: ", "))
                        .foregroundStyle(.secondary)
                }
                ForEach(report.checks, id: \.index) { check in
                    DisclosureGroup("Validation · #\(check.index)") {
                        ForEach(check.comparisons, id: \.reference) { pair in
                            VStack(alignment: .leading, spacing: 3) {
                                Label(
                                    pair.reference,
                                    systemImage: pair.passes ? "checkmark.circle" : "minus.circle")
                                if pair.subsetPassed == false {
                                    Text("Pass or tool accuracy regressed").foregroundStyle(.orange)
                                }
                                Text(
                                    String(
                                        format:
                                            "%d recovered · %d lost · 95%% time interval %+.2f to %+.2f s",
                                        pair.gained, pair.lost, pair.lower, pair.upper))
                                Text(
                                    String(
                                        format: "95%% accuracy interval %+.1f to %+.1f points",
                                        100 * pair.hitLower, 100 * pair.hitUpper))
                            }.font(.caption).frame(maxWidth: .infinity, alignment: .leading).padding(
                                .vertical, 4)
                        }
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(15).background(
            ui.accent.opacity(0.08), in: .rect(cornerRadius: ui.corner(.card)))
        if !run.plan.isComparison && !run.rows.isEmpty {
            ComparisonBoard(rows: ComparisonLine.campaign(run), recommendation: report?.winner?.id)
                .id(run.id)
        }
        if let study = report?.study {
            StudyInsights(review: study, agent: report?.agentReview ?? false)
        }
        SettingsGroup(
            "Measurements",
            note:
                run.plan.isComparison ? "Each block uses a fresh process and a separate warm-up." : "The diamond marks a pilot with no other eligible pilot better on every measured dimension. Time excludes setup."
        ) {
            ForEach(run.rows.indices.reversed(), id: \.self) { i in
                let row = run.rows[i]
                let hit =
                    report?.frontier.contains(where: { $0.index == row.job.index }) == true
                    && row.job.stage == .pilot
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(row.result.trial.label)
                        Text(row.result.trial.profile.engineLabel)
                        if let proposal = row.job.proposal { Text(proposal.reason) }
                        if run.plan.isComparison, row.job.stage.full {
                            protectedScores(row.result, tools: Set(run.plan.toolIDs ?? []))
                        }
                        TrialDiagnostics(row: row, review: report?.study)
                        Text(
                            String(
                                format: "%.2f GiB peak · %.1f s setup · %@", row.result.peak,
                                row.setupSeconds, row.thermal))
                    }.frame(maxWidth: .infinity, alignment: .leading).font(.caption).foregroundStyle(
                        .secondary)
                } label: {
                    HStack {
                        Text(
                            (hit ? "◇ " : "")
                                + (row.job.proposal?.proposal?.strategy.rawValue ?? row.job.proposal?
                                    .method.rawValue ?? (run.plan.reference == row.job.trial ? "Reference" : row.job.stage.rawValue))
                                + (row.job.index < 0 ? "" : " #\(row.job.index)"))
                        Spacer()
                        Text(
                            "\(row.result.hits)/\(row.result.samples.count) · \(row.result.total.formatted(.number.precision(.fractionLength(1))))s"
                        )
                    }.font(.callout.monospacedDigit())
                }.padding(ui.layout.inset)
            }
        }
    }

    @ViewBuilder private func protectedScores(_ result: TrialResult, tools: Set<String>) -> some View {
        ForEach(0..<Stage.final.passes, id: \.self) { pass in
            let samples = result.samples.filter { $0.pass == pass }
            let original = samples.filter { $0.prompt.hasPrefix("app-") }
            let calls = samples.filter { tools.contains($0.prompt) }
            Text("Pass \(pass + 1) · Original \(original.count(where: \.correct))/\(original.count) · Tools \(calls.count(where: \.correct))/\(calls.count)")
        }
    }
}
