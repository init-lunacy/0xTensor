import SwiftUI

struct BenchmarkView: View {
    @Environment(\.tensorTheme) private var ui
    @Bindable var bench: BenchmarkController
    var body: some View {
        SettingsList {
            VStack(alignment: .leading, spacing: ui.layout.inset) {
                HStack {
                    Label("Local simulation", systemImage: "chart.xyaxis.line").font(.headline)
                    Spacer()
                    Menu {
                        Picker("Problem set", selection: $bench.suite) {
                            ForEach(BenchmarkRequest.Suite.allCases, id: \.self) { suite in
                                Text(suite.rawValue).tag(suite)
                            }
                        }.pickerStyle(.inline)
                    } label: {
                        HStack(spacing: ui.layout.tight) {
                            Text(bench.suite.rawValue).fontWeight(.medium)
                            Image(systemName: "chevron.down").font(.caption.bold())
                        }.foregroundStyle(ui.accent).padding(.horizontal, ui.layout.gap).padding(.vertical, 5)
                            .background(.background.opacity(0.85), in: .rect(cornerRadius: ui.corner(.thumbnail)))
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .accessibilityLabel("Problem set").accessibilityValue(bench.suite.rawValue)
                }
                HStack(spacing: 18) {
                    choice("Finalists", values: [1, 2, 3], selection: $bench.finalists)
                    choice("Pilots", values: [4, 8, 16, 32, 64, 128], selection: $bench.budget)
                    choice(
                        "Cases", values: [1, 4, 8, 16, 32], selection: $bench.blocks,
                        multiplier: bench.suite.families)
                }
                Text(description).font(.caption).foregroundStyle(.secondary)
            }.padding(ui.layout.padding).background(
                InterfaceTheme.rail, in: .rect(cornerRadius: ui.corner(.card))
            ).disabled(bench.active)
            if let message = bench.issue { Text(message).font(.callout).foregroundStyle(.secondary) }
            if bench.active {
                ProbeGrid(total: bench.count, filled: Double(bench.completed))
                ProgressView(
                    "Comparing \(bench.completed) of \(bench.count) cases",
                    value: Double(bench.completed), total: Double(bench.count)
                ).tint(ui.accent)
            } else if let result = bench.result {
                BenchmarkScores(result: result)
            } else {
                VStack(alignment: .leading, spacing: ui.layout.gap) {
                    Text("What gets measured").font(.headline)
                    Label(
                        "How much of the best achievable gain survives validation", systemImage: "target"
                    )
                    Label("Where each scheduler stops too soon", systemImage: "flag.checkered")
                    Label("Estimated time spent testing and switching models", systemImage: "stopwatch")
                    Text("Runs offline without loading weights, reading chats or changing your model.")
                        .foregroundStyle(.secondary).font(.caption)
                }.font(.callout).padding(ui.layout.small).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    private func choice(_ name: String, values: [Int], selection: Binding<Int>, multiplier: Int = 1)
        -> some View
    {
        HStack {
            Text(name)
            Spacer()
            Menu {
                ForEach(values, id: \.self) { v in
                    Button(String(v * multiplier)) { selection.wrappedValue = v }
                }
            } label: {
                HStack(spacing: ui.layout.tight) {
                    Text(String(selection.wrappedValue * multiplier)).monospacedDigit()
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }.padding(.horizontal, ui.layout.gap).padding(.vertical, 4).foregroundStyle(.primary)
                    .background(.background.opacity(0.8), in: .rect(cornerRadius: ui.corner(.detail)))
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(name)
        }
    }
    private var description: String {
        switch bench.suite {
        case .standard:
            "Eight problem types with hidden optima, noisy readings, interacting settings and expensive changes."
        case .history:
            "Repeat the standard comparison with six identical historical measurements available to each planner."
        case .conflict:
            "Speed and accuracy pull in different directions. Faster configurations must still pass all quality protections."
        case .transfer:
            "The questions get harder after screening. Some settings lose accuracy on tools or regression questions."
        case .recipes:
            "Compare related weight edits, irregular changes and settings that behave independently."
        case .stress:
            "Four harder problems with rare best settings, competing peaks and unfamiliar interactions."
        }
    }
}
struct BenchmarkScores: View {
    @Environment(\.tensorTheme) private var ui
    let result: BenchmarkResult
    private func label(_ name: String) -> String {
        switch name {
        case "3.0": return "Portfolio"
        case "3.1": return "Cost-aware"
        case "3.2": return "Adaptive"
        case "3.3": return "Observed"
        case "3.4": return "Controlled"
        case "coordinate": return "Coordinate"
        case "random": return "Random"
        default: return name.capitalized
        }
    }
    var body: some View {
        SettingsGroup(
            "Recovered improvement",
            note:
                "Share of the available gain retained after simulated validation. Use Autopilot for real model measurements."
        ) {
            VStack(alignment: .leading, spacing: ui.layout.gap) {
                Text("\(result.title) · \(result.trials) cases · \(result.budget) pilots").font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(result.scores) { s in
                    HStack {
                        Text(label(s.id)).fontWeight(s.id == "3.4" ? .semibold : .regular).frame(
                            width: 85, alignment: .leading)
                        GeometryReader { g in
                            Capsule().fill(.secondary.opacity(0.13)).overlay(alignment: .leading) {
                                Capsule().fill(
                                    s.id == "3.4" ? ui.accent : Color.secondary.opacity(0.65)
                                ).frame(width: g.size.width * s.recovered)
                            }
                        }.frame(height: 7).accessibilityHidden(true)
                        Text(s.recovered, format: .percent.precision(.fractionLength(1)))
                            .monospacedDigit().frame(width: 60, alignment: .trailing)
                    }.font(.callout)
                }
                Divider()
                DisclosureGroup("Search details") {
                    ForEach(result.scores) { s in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(label(s.id) + " · " + s.id).fontWeight(.semibold)
                            Text(
                                "\(s.exact)/\(s.possible) exact optima · \(s.missedStops) costly early stops"
                            )
                            Text(
                                "Mean simulated time  "
                                    + (s.averageSeconds / 60).formatted(
                                        .number.precision(.fractionLength(1))) + " min")
                        }.font(.caption).frame(maxWidth: .infinity, alignment: .leading).padding(
                            .vertical, 5)
                    }
                    Text(
                        "Exact hits exclude zero-gain cases. A costly stop leaves more than half a utility point undiscovered."
                    ).font(.caption).foregroundStyle(.secondary)
                }
                DisclosureGroup("By problem type") {
                    ForEach(Set(result.rows.map(\.terrain)).sorted(), id: \.self) { terrain in
                        let rows = result.rows.filter { $0.terrain == terrain }
                        HStack {
                            Text(terrain.capitalized)
                            Spacer()
                            ForEach(["3.3", "3.4"], id: \.self) { name in
                                let score = BenchmarkResult.Score(
                                    name, rows.filter { $0.method == name })
                                Text(
                                    label(name) + "  "
                                        + (score.possible == 0
                                            ? "—"
                                            : score.recovered.formatted(
                                                .percent.precision(.fractionLength(1))))
                                ).frame(width: 120, alignment: .trailing)
                            }
                        }.font(.caption.monospacedDigit()).padding(.vertical, 3)
                    }
                }
            }.padding(13)
        }
    }
}
