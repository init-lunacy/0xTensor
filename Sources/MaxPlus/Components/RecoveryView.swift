import SwiftUI

/// Every empty or interrupted view keeps its next safe action beside the explanation.
struct RecoveryView<Actions: View>: View {
    @Environment(\.tensorTheme) private var ui
    let motif: MatrixMotif
    let title: String
    let detail: String
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 12) {
            MatrixMark(motif, scale: .feature, value: 0.55, suspended: true)
                .foregroundStyle(ui.accent)
            Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(detail).foregroundStyle(.secondary).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 340)
            ViewThatFits(in: .horizontal) {
                HStack { actions }
                VStack { actions }
            }.padding(.top, 4)
        }
        .multilineTextAlignment(.center).padding(.vertical, 24)
        .frame(maxWidth: .infinity)
        .modifier(PaneArrival())
    }
}
