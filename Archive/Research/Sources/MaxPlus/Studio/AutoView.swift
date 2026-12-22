import SwiftUI

struct AutoView: View {
    @Environment(\.tensorTheme) private var ui
    let openResults: () -> Void
    let resume: (Measurement) -> Void
    @Environment(Workspace.self) private var store
    @State private var showCandidates = false

    private func option(_ key: WritableKeyPath<AutoOptions, Bool?>) -> Binding<Bool> {
        Binding(
            get: { store.lab.options[keyPath: key] == true },
            set: { store.lab.options[keyPath: key] = $0 })
    }

    var body: some View {
        @Bindable var lab = store.lab
        let options = lab.options.protected
        let discovering = options.depth == .discovery
        let candidates = options.candidates(
            available: Set(Weights.allCases.filter { $0.available(store.engine.root) }))
        let count = options.requestCount(candidates.count)
        let planned = candidates.count + options.steps
        SettingsList {
            VStack(alignment: .leading, spacing: ui.layout.inset) {
                Picker("Search depth", selection: $lab.options.depth) {
                    ForEach(AutoDepth.allCases, id: \.self) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
                Text(options.depth.detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: ui.layout.inset) {
                    metric("\(planned)", "Profiles")
                    if options.adaptive == true {
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        metric("≤ \(AdaptiveScreen.capacity(planned))", "Round two")
                    }
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    metric("\(min(candidates.count, options.finalists))", "Finalists")
                    Divider().frame(height: 35)
                    metric(options.repeatFinal ? "2 × 106" : "106", "Per finalist")
                }.padding(.vertical, ui.layout.padding).padding(.horizontal, ui.layout.gap)
                    .background(ui.accent.opacity(0.075), in: .rect(cornerRadius: ui.corner(.card)))
                if let partial = lab.interrupted, let evidence = partial.automatic {
                    Button {
                        resume(partial)
                    } label: {
                        Label(
                            "Resume \(evidence.options.depth.label) · \(evidence.pilots.count) profiles saved",
                            systemImage: "play.circle")
                    }.buttonStyle(.bordered)
                }
                if let previous = lab.recent.first(where: { $0.automatic != nil }) {
                    Button {
                        lab.show(previous)
                        openResults()
                    } label: {
                        Label("View last Auto Tune results", systemImage: "chart.bar.xaxis")
                            .foregroundStyle(ui.accent).padding(.vertical, 4)
                    }.buttonStyle(SoftButton())
                }
            }
            if discovering { DiscoverySettings(options: $lab.options) }
            SettingsGroup(
                "Screening",
                note: options.adaptive == true
                    ? (discovering
                        ? "Allow 30 seconds per pilot question. A timeout counts as a miss. The next 12 questions and the full tests keep their normal limits."
                        : "Every profile gets 8 questions. A leading group gets 12 more. With multiple places, the fastest profile within one hit of the leader can advance. Screening scores stay separate from the final test.")
                    : "Use the original eight-question pilot for a shorter comparison."
            ) {
                if !discovering {
                    SettingToggle("Adaptive screening", "line.3.horizontal.decrease", option(\.adaptive))
                    SettingDivider()
                }
                HStack(spacing: ui.layout.gap) {
                    Image(systemName: "flag.checkered").frame(width: 18).foregroundStyle(ui.accent)
                    Text("Finalists")
                    Spacer()
                    Picker("Finalists", selection: $lab.options.finalists) {
                        ForEach(1...3, id: \.self) { Text("\($0)").tag($0) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 120)
                }.padding(.horizontal, 15).frame(height: 43)
                if !discovering {
                    SettingDivider()
                    SettingToggle(
                        "Include zero-temperature routing", "thermometer.low", $lab.options.includeGreedy
                    )
                    if options.depth != .focused {
                        SettingDivider()
                        SettingToggle(
                            "Build missing calibrated copies", "square.stack.3d.up",
                            $lab.options.buildNew)
                        if options.buildNew {
                            Text(
                                "Fits separate 4-bit and 8-bit copies. Uses extra storage and preserves the originals."
                            )
                            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, ui.layout.padding)
                            .padding(.bottom, 12)
                        }
                    }
                }
            }
            SettingsGroup(
                "Quality checks",
                note:
                    "A challenger must match each baseline’s total hits and improve its weighted score without taking longer. A tie in accuracy requires at least 3% less time."
            ) {
                if discovering {
                    Label(
                        "Max Plus before and after · 14 protected on each pass",
                        systemImage: "lock.shield"
                    )
                    .font(.callout).foregroundStyle(ui.accent).padding(ui.layout.padding)
                } else {
                    SettingToggle(
                        "Protect the original 14 on each pass", "checkmark.shield",
                        option(\.protectRegression))
                    SettingDivider()
                    SettingToggle("Repeat all 106 in a second order", "repeat", $lab.options.repeatFinal)
                    SettingDivider()
                    SettingToggle(
                        "Recheck Max Plus after the finalists", "arrow.clockwise", option(\.recheck))
                }
                SettingDivider()
                SettingToggle(
                    "Enforce Optimize’s \(lab.plan.minimumAccuracy)% floor", "target",
                    $lab.options.customFloor)
            }
            SettingsGroup(
                "Workload",
                note:
                    "Up to \(count) measured replies plus warm-ups. Set memory and metric priorities in Optimize. You decide whether to apply the result."
            ) {
                DisclosureGroup(
                    "\(discovering ? "Starting configurations" : "Pilot configurations") · \(candidates.count)",
                    isExpanded: $showCandidates
                ) {
                    ForEach(candidates) { candidate in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(candidate.label)
                            Text(candidate.profile.engineLabel).font(.caption).foregroundStyle(
                                .secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                    }
                }.padding(ui.layout.padding)
            }
        }.animation(ui.motion.reveal, value: options.depth)
            .animation(ui.motion.reveal, value: options.adaptive)
    }

    private func metric(_ value: String, _ title: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.system(size: ui.type.action, weight: .semibold, design: .rounded))
                .foregroundStyle(ui.accent).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

extension AutoDepth {
    var detail: String {
        switch self {
        case .focused: "Compare Focus and Apex 32 on tuned Metal with an INT8 cache."
        case .wide: "Explore targeted changes to weights, reasoning, routing, cache precision and Metal."
        case .discovery:
            "Build isolated models, measure them on this Mac and use the results to design the next candidates. Only the finalists see the full test alongside Max Plus."
        case .exhaustive:
            "Try every available combination of weights, Metal and cache precision with Apex. Allow an hour or more."
        }
    }
}

/// Preserve original rows, including eliminated entries, in the order measured.
struct PilotSummary: View {
    @Environment(\.tensorTheme) private var ui
    let evidence: AutoEvidence
    let shortlist: [Trial]
    @State private var expanded = false
    private var heading: String {
        if let round = evidence.followup {
            return "Screening · \(evidence.pilots.count) entered · \(round.count) advanced"
        }
        return "Pilot results · \(evidence.pilots.count) configurations"
    }
    var body: some View {
        DisclosureGroup(heading, isExpanded: $expanded) {
            ForEach(evidence.pilots) { result in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(result.trial.label)
                        Text(result.trial.profile.engineLabel).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(String(format: "%d/8  ·  %.1f s", result.hits, result.total))
                        if let extra = evidence.followup?.first(where: { $0.id == result.id }) {
                            Text(String(format: "%d/12  ·  %.1f s", extra.hits, extra.total))
                                .foregroundStyle(ui.accent).font(.caption)
                        }
                    }.monospacedDigit()
                    if shortlist.contains(result.trial) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(ui.accent)
                            .accessibilityLabel("Finalist").help("Selected for full evaluation")
                    }
                }.padding(.vertical, 4)
            }
        }.padding(ui.layout.inset).tensorSurface(.inset, fill: ui.mist)
    }
}
