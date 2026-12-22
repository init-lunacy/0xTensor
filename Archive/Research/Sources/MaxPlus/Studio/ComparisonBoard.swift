import SwiftUI

/// A read-only view of the run. Chart ordering and inspection never change selection.
struct ComparisonLine: Identifiable {
    let id: Int
    let group: String
    let result: TrialResult
    let assessment: String
    let speed: Double?

    init(id: Int, group: String, result: TrialResult, assessment: String) {
        self.id = id
        self.group = group
        self.result = result
        self.assessment = assessment
        let rates = result.speeds
        speed = rates.isEmpty ? nil : TrialResult.middle(rates)
    }

    static func measurements(_ run: Measurement) -> [Self] {
        run.results.enumerated().map { index, result in
            let score = run.automatic == nil
                ? result.score(run.plan) : AutoSelection.points(result, plan: run.plan)
            let reason: String
            if let score {
                reason = String(format: "%.2f weighted points", score)
            } else if result.samples.count < run.plan.corpus.count * run.plan.repetitions {
                reason = "Waiting for the complete test set"
            } else if result.accuracy * 100 < Double(run.plan.minimumAccuracy) {
                reason = "Below the accuracy floor"
            } else if result.peak > Double(run.plan.maximumGiB) {
                reason = "Over the memory limit"
            } else {
                reason = "No eligible score for this plan"
            }
            return Self(id: index, group: run.plan.corpus.label, result: result, assessment: reason)
        }
    }

    static func campaign(_ run: Campaign) -> [Self] {
        run.rows.enumerated().map { index, row in
            let stage = row.job.stage
            return Self(id: index, group: stage.full ? "Full checks" : stage.rawValue,
                        result: row.result, assessment: stage.rawValue + " · " + row.thermal)
        }
    }

    enum Metric: String, CaseIterable {
        case decode = "Decode", quality = "Accuracy", first = "First text", memory = "Peak", time = "Total"
        var unit: String {
            switch self {
            case .decode: "tok/s"
            case .quality: "%"
            case .first, .time: "s"
            case .memory: "GiB"
            }
        }
    }
    func value(_ metric: Metric) -> Double? {
        guard !result.samples.isEmpty else { return nil }
        switch metric {
        case .decode: return speed
        case .quality: return result.accuracy * 100
        case .first: return result.first > 0 ? result.first : nil
        case .time: return result.total > 0 ? result.total : nil
        case .memory: return result.peak > 0 ? result.peak : nil
        }
    }
    func contrast(with other: Self) -> String? {
        guard id != other.id, group == other.group, !result.samples.isEmpty,
              result.samples.count == other.result.samples.count else { return nil }
        let hits = result.hits - other.result.hits
        let delta = result.total - other.result.total
        let timing = abs(delta) < 0.005 ? "same total time"
            : String(format: "%.2f s %@", abs(delta), delta < 0 ? "faster" : "slower")
        let quality = hits == 0 ? "same number correct" : "\(abs(hits)) \(hits > 0 ? "more" : "fewer") correct"
        return "Compared with #\(other.id + 1) · \(timing) · \(quality)"
    }

    func display(_ metric: Metric) -> String {
        guard let value = value(metric), value.isFinite else { return "—" }
        return String(format: metric == .first || metric == .memory ? "%.2f" : "%.1f", value)
    }
}

struct ComparisonBoard: View {
    @Environment(\.tensorTheme) private var ui
    let rows: [ComparisonLine]
    let recommendation: String?
    @State private var metric = ComparisonLine.Metric.decode
    @State private var chosen: Int?
    @State private var stage: String?
    @State private var hovered: Int?

    var body: some View {
        let stages = rows.reduce(into: [String]()) { if !$0.contains($1.group) { $0.append($1.group) } }
        let group = stage ?? stages.last ?? ""
        let visible = rows.filter { $0.group == group }
        let selected = visible.first { $0.id == chosen }
            ?? visible.first { $0.result.id == recommendation } ?? visible.last
        let maximum = metric == .quality ? 100 : max(0.001, visible.compactMap { $0.value(metric) }.max() ?? 1)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Compare measurements").font(.headline)
                Spacer()
                if stages.count > 1 {
                    Picker("Test stage", selection: Binding(get: { group }, set: { stage = $0; chosen = nil })) {
                        ForEach(stages, id: \.self) { Text($0) }
                    }.labelsHidden().fixedSize()
                } else { Text(group).foregroundStyle(.secondary) }
            }
            Picker("Bar measure", selection: $metric) {
                ForEach(ComparisonLine.Metric.allCases, id: \.self) { Text($0.rawValue) }
            }.pickerStyle(.segmented).labelsHidden()
            HStack {
                Text("Profile")
                Spacer()
                Text(metric.unit).frame(width: 58, alignment: .trailing)
                Text("Checks").frame(width: 74, alignment: .trailing)
            }.font(ui.type.metricLabel).foregroundStyle(.secondary).padding(.horizontal, 9)
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(visible) { line in
                        bar(line, selected: selected?.id == line.id, maximum: maximum)
                    }
                }
            }.frame(height: min(224, 34 * CGFloat(visible.count))).scrollBounceBehavior(.basedOnSize)
            if let selected {
                Divider()
                Text(selected.result.trial.label + " · " + selected.result.trial.profile.engineLabel)
                    .font(.callout.weight(.medium)).textSelection(.enabled)
                Text(selected.assessment).font(.callout).foregroundStyle(.secondary)
                if selected.result.id == recommendation,
                   let faster = visible.filter({ $0.result.total < selected.result.total })
                      .min(by: { $0.result.total < $1.result.total }),
                   let comparison = selected.contrast(with: faster) {
                    Text(comparison).font(.callout.weight(.medium))
                }
                if let reference = visible.first(where: { $0.result.id == recommendation }) ?? visible.first,
                    let explanation = selected.contrast(with: reference) {
                    Text(explanation).font(.callout.weight(.medium))
                }
                HStack {
                    ForEach(ComparisonLine.Metric.allCases, id: \.self) { axis in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(axis.rawValue).foregroundStyle(.secondary)
                            Text(selected.display(axis) + " " + axis.unit).monospacedDigit()
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.font(.caption)
            }
        }.padding(14).tensorSurface(.inset, fill: ui.mist)
    }

    private func bar(_ line: ComparisonLine, selected: Bool, maximum: Double) -> some View {
        let endorsed = line.result.id == recommendation && line.group == rows.last?.group
        let value = line.value(metric)
        return Button { chosen = line.id } label: {
            HStack(spacing: 8) {
                Text(String(format: "%02d", line.id + 1)).font(ui.type.metricLabel)
                Text(line.result.trial.label).lineLimit(1).truncationMode(.middle)
                    .frame(width: 124, alignment: .leading)
                Image(systemName: "checkmark.seal.fill").opacity(endorsed ? 1 : 0)
                    .help(endorsed ? "Recommended profile" : "")
                GeometryReader { bounds in
                    Capsule().fill(selected ? ui.accent : InterfaceTheme.muted.opacity(0.60))
                        .frame(width: bounds.size.width * min(1, max(0, (value ?? 0) / maximum)))
                        .animation(ui.motion.unfold, value: metric)
                }.frame(height: 6)
                Text(line.display(metric)).frame(width: 58, alignment: .trailing)
                Text("\(line.result.hits)/\(line.result.samples.count)").frame(width: 74, alignment: .trailing)
            }.font(.callout.monospacedDigit()).padding(.horizontal, 9).frame(height: 32)
                .background(selected ? ui.selection : hovered == line.id ? ui.hover : .clear,
                            in: .rect(cornerRadius: ui.corner(.row)))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .onHover { over in hovered = over ? line.id : nil }
            .accessibilityLabel("\(line.result.trial.label), \(metric.rawValue) \(line.display(metric)) \(metric.unit), \(line.result.hits) of \(line.result.samples.count) correct")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help(line.result.trial.label + " · " + line.assessment)
    }
}
