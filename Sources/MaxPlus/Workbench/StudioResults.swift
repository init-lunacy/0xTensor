import SwiftUI

struct StudioResults: View {
    let run: Campaign
    let report: CampaignReport?
    let apply: (Trial) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(run.plan.options.source.title).font(.title3.bold())
            Text(
                "\(run.plan.device.chip) · \(run.plan.device.gpuCores) GPU cores · \(run.plan.device.power)"
            ).foregroundStyle(.secondary)
            if let report {
                Label(
                    report.summary,
                    systemImage: report.agentReview
                        ? "person.crop.circle.badge.questionmark"
                        : (report.unstable
                            ? "exclamationmark.triangle"
                            : (run.plan.options.protectedRun ? "checkmark.shield" : "chart.xyaxis.line"))
                )
                .font(.headline).foregroundStyle(Color.iris)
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
            Color.iris.opacity(0.08), in: .rect(cornerRadius: 14))
        if let study = report?.study {
            StudyInsights(review: study, agent: report?.agentReview ?? false)
        }
        SettingsGroup(
            "Measurements",
            note:
                "The diamond marks a pilot with no other eligible pilot better on every measured dimension. Time excludes setup."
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
                                    .method.rawValue ?? row.job.stage.rawValue)
                                + (row.job.index < 0 ? "" : " #\(row.job.index)"))
                        Spacer()
                        Text(
                            "\(row.result.hits)/\(row.result.samples.count) · \(row.result.total.formatted(.number.precision(.fractionLength(1))))s"
                        )
                    }.font(.callout.monospacedDigit())
                }.padding(12)
            }
        }
    }
}
