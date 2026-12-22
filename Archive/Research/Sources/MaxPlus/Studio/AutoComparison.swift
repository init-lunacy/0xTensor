import SwiftUI

/// Show both controls on the same axis. Shorter bars mean less time spent waiting.
struct AutoComparison: View {
    @Environment(\.tensorTheme) private var ui
    let run: Measurement
    var body: some View {
        if let baseline = run.results.first {
            let closing = run.automatic?.closingControl
            let longest = max(closing?.total ?? 0, run.results.map(\.total).max() ?? 1)
            VStack(alignment: .leading, spacing: ui.layout.section) {
                HStack {
                    Text("Response time").font(.headline)
                    Spacer()
                    Text("Shorter is faster").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(run.results) { row in
                    let isControl = row.id == baseline.id
                    ResultBar(
                        row: row, label: isControl ? "Opening baseline" : row.trial.profile.label,
                        longest: longest, control: isControl,
                        reference: isControl ? nil : baseline)
                }
                if let closing {
                    ResultBar(
                        row: closing, label: "Closing baseline", longest: longest,
                        control: true, reference: nil)
                    Label(
                        run.automatic?.controlSource == nil
                            ? "A challenger must qualify against both baselines."
                            : "Replayed with a separate closing baseline.",
                        systemImage: "checkmark.shield"
                    )
                    .foregroundStyle(.secondary).font(.callout)
                } else {
                    Label("Single baseline only", systemImage: "exclamationmark.circle")
                        .font(.callout).foregroundStyle(.orange)
                }
                Text(
                    "Times exclude warm-up, model switches and screening. Exact tool answers can skip generation."
                )
                .font(.caption).foregroundStyle(.secondary)
            }.padding(15).tensorSurface(.card, fill: ui.mist)
        }
    }
}

private struct ResultBar: View {
    @Environment(\.tensorTheme) private var ui
    let row: TrialResult
    let label: String
    let longest: Double
    let control: Bool
    let reference: TrialResult?
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).fontWeight(.medium).lineLimit(2)
                Spacer(minLength: 5)
                Text("\(row.hits)/\(row.samples.count)").fontWeight(.semibold)
                Text(String(format: "%.1f s", row.total)).frame(minWidth: 63, alignment: .trailing)
            }.monospacedDigit()
            GeometryReader { geo in
                Capsule().fill(Color.primary.opacity(0.06)).overlay(alignment: .leading) {
                    Capsule().fill(control ? Color.secondary.opacity(0.65) : ui.accent)
                        .frame(width: geo.size.width * min(1, row.total / max(0.001, longest)))
                }
            }.frame(height: 6).accessibilityHidden(true)
            Text(row.trial.profile.engineLabel + " · " + row.trial.effort.label)
                .font(.caption).foregroundStyle(.secondary)
            ForEach(Set(row.samples.map(\.pass)).sorted(), id: \.self) { pass in
                let samples = row.samples.filter { $0.pass == pass }
                let legacy = samples.filter { $0.prompt.hasPrefix("app-") }
                HStack {
                    Text("Pass \(pass+1)")
                    Text("\(samples.filter(\.correct).count)/\(samples.count) correct")
                    Text("Original \(legacy.filter(\.correct).count)/\(legacy.count)")
                    Spacer(minLength: 4)
                    Text(String(format: "%.1f s", samples.reduce(0.0) { $0 + $1.seconds }))
                }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if let reference {
                let pairs = zip(reference.samples, row.samples)
                let gains = pairs.filter { !$0.0.correct && $0.1.correct }.count
                let losses = pairs.filter { $0.0.correct && !$0.1.correct }.count
                let change = 100 * (row.total / reference.total - 1)
                Text(
                    String(
                        format: "%+.1f%% time vs opening  ·  %d gained  ·  %d missed", change, gains,
                        losses)
                )
                .font(.caption).foregroundStyle(.secondary)
            }
        }.accessibilityElement(children: .combine)
    }
}
