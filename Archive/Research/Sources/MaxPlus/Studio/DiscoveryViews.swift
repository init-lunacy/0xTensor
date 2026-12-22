import SwiftUI

struct DiscoverySettings: View {
    @Environment(\.tensorTheme) private var ui
    @Binding var options: AutoOptions
    private var budget: Binding<Int> {
        Binding(get: { options.protected.steps }, set: { options.iterations = $0 })
    }
    var body: some View {
        SettingsGroup(
            "Discovery",
            note:
                "Uses extra disk space for local copies. Connect power for a long run. The 22 GiB engine cap and any lower limit in Optimize apply."
        ) {
            Stepper(value: budget, in: 1...6) {
                Label("Refinements · \(budget.wrappedValue)", systemImage: "arrow.triangle.2.circlepath")
                    .monospacedDigit()
            }.padding(ui.layout.padding)
            SettingDivider()
            VStack(alignment: .leading, spacing: ui.layout.gap) {
                Label("Rank projections for 4-bit and 8-bit edits", systemImage: "square.stack.3d.up")
                Label(
                    "Vary LoRA strength and attention or expert layers",
                    systemImage: "slider.horizontal.3")
                Label("Calibrate DFlash and compare computation policies", systemImage: "bolt")
                Label("Compare Metal, cache, GPU share and verification", systemImage: "cpu")
                Label(
                    "Test one change at a time against its parent",
                    systemImage: "arrow.triangle.branch")
            }.font(.callout).foregroundStyle(.secondary).padding(ui.layout.padding)
        }
    }
}

struct SearchSummary: View {
    @Environment(\.tensorTheme) private var ui
    let run: Measurement
    let review: SearchReview
    let history: [Measurement]

    var body: some View {
        let needsReview = review.plateau && run.agentReview(in: history)
        VStack(alignment: .leading, spacing: 7) {
            Label(
                needsReview
                    ? "Try Autopilot"
                    : review.plateau ? "Refinements stalled" : "Discovery progress",
                systemImage: needsReview
                    ? "person.crop.circle.badge.questionmark" : "chart.line.uptrend.xyaxis"
            )
            .font(.headline)
            Text(
                "\(review.steps.filter(\.improved).count) of \(review.steps.count) refinements improved on their parent · \(review.deadlineCount) timeouts · \(review.toolErrors) tool failures"
            )
            if !review.persistentMisses.isEmpty {
                Text("All three leaders missed " + review.persistentMisses.joined(separator: ", "))
            }
            if !review.findings.isEmpty {
                DisclosureGroup("Time spent on misses") {
                    ForEach(review.findings, id: \.prompt) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(item.prompt)
                                Spacer()
                                Text(String(format: "%d misses · %.1f s", item.misses, item.secondsLost))
                            }
                            Text(
                                "\(item.failedTools) with tool errors · \(item.timeouts) timeouts · \(item.outputLimits) output limits"
                            )
                            .font(.caption).foregroundStyle(.secondary)
                        }.monospacedDigit().padding(.vertical, 4)
                    }
                }
            }
            if needsReview {
                Text(
                    "Two Discover runs stalled. Use Autopilot to explore the registered combinations before considering agent review."
                )
            } else if review.plateau {
                Text(
                    "The last three changes did not improve their parents. A single run cannot establish a limit."
                )
            }
        }.font(.callout).frame(maxWidth: .infinity, alignment: .leading).padding(ui.layout.inset)
            .background(ui.accent.opacity(0.07), in: .rect(cornerRadius: ui.corner(.inset)))
    }
}

struct DiscoveryLedger: View {
    @Environment(\.tensorTheme) private var ui
    let evidence: AutoEvidence
    let plan: Experiment
    var body: some View {
        DisclosureGroup("How Auto Tune chose each candidate") {
            ForEach(evidence.pilots.indices, id: \.self) { index in
                let row = evidence.pilots[index]
                let previous = Array(evidence.pilots.prefix(index))
                let proposal = try? Discovery.next(
                    previous, plan: plan, version: evidence.options.searchVersion ?? 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(index + 1) · \(row.trial.profile.label)").fontWeight(.medium)
                    Text(row.trial.profile.engineLabel).foregroundStyle(.secondary)
                    if let proposal { Text(proposal.reason) }
                    if let parent = previous.firstIndex(where: { $0.trial == proposal?.parent }) {
                        Text(
                            "Compared with #\(parent+1) · " + PilotChange(row, previous[parent]).summary
                        )
                        .font(.caption.monospacedDigit())
                    }
                    if let rate = row.acceptance {
                        Text(
                            "Session draft acceptance \(rate.formatted(.percent.precision(.fractionLength(1))))"
                        ).foregroundStyle(ui.accent)
                    }
                }.font(.callout).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, ui.layout.tight)
                if index + 1 < evidence.pilots.count { Divider() }
            }
        }.padding(ui.layout.inset).tensorSurface(.inset, fill: ui.mist)
    }
}
