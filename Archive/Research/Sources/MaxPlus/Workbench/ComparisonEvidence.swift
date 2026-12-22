import SwiftUI

struct ComparisonEvidence: View {
    @Environment(\.tensorTheme) private var ui
    let test: ControlledResult

    var body: some View {
        DisclosureGroup("Controlled comparison") {
            VStack(alignment: .leading, spacing: ui.layout.small) {
                Text("#\(test.reference) → #\(test.challenger)").fontWeight(.semibold)
                ForEach(test.changes, id: \.self) { Text($0).foregroundStyle(.secondary) }
                if test.changes.count > 1 {
                    Text("Several settings changed together. The result applies to the whole profile.")
                }
                if let screen = test.screen {
                    LabeledContent("Initial utility gap", value: range(screen.utility))
                }
                if !test.order.isEmpty {
                    LabeledContent("Order", value: test.order.map { "#\($0)" }.joined(separator: " → "))
                    LabeledContent("Additional time", value: String(format: "%.1f s", test.cost))
                }
                if let estimate = test.estimate {
                    LabeledContent(
                        "Utility by order",
                        value: estimate.orderEffects.map { String(format: "%+.2f", $0) }.joined(
                            separator: " · "))
                    LabeledContent("Paired utility · points", value: range(estimate.utility))
                    LabeledContent("Response time · %", value: range(estimate.timePercent))
                    LabeledContent("Gained · lost", value: "\(estimate.gains) · \(estimate.losses)")
                    LabeledContent(
                        "Changed on repeat", value: "\(estimate.changed) of \(estimate.questions)")
                    LabeledContent(
                        "Loss risk · 95% upper bound",
                        value: estimate.lossRiskUpper.formatted(.percent.precision(.fractionLength(1))))
                    Text(
                        "Positive utility favors the second profile. Negative time means faster replies. Brackets give a nominal \(estimate.utility.nominal.formatted(.percent.precision(.fractionLength(1)))) median interval across questions. The risk bound counts any loss in either order. Both estimates assume independent questions."
                    ).foregroundStyle(.secondary)
                }
                Text(test.decision).fontWeight(.medium)
            }.font(.caption.monospacedDigit()).padding(.vertical, ui.layout.tight)
        }
    }
    private func range(_ band: MedianBand) -> String {
        String(format: "%+.2f [%+.2f, %+.2f]", band.median, band.lower, band.upper)
    }
}
