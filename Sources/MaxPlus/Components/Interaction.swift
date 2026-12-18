import SwiftUI

enum Motion {
    static let touch = Animation.smooth(duration: 0.15)
    static let reveal = Animation.smooth(duration: 0.26)
    static let travel = Animation.spring(duration: 0.34, bounce: 0.08)
}

struct RailSurface: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Rectangle().fill(.regularMaterial)
            LinearGradient(
                colors: [
                    Color.iris.opacity(scheme == .dark ? 0.08 : 0.045), .clear,
                    Color.iris.opacity(0.04),
                ], startPoint: .topLeading,
                endPoint: .bottomTrailing)
        }.allowsHitTesting(false)
    }
}

/// The same selection shape moves between navigation items within one rail.
struct RailButton: View {
    let title: String
    let icon: String
    let selected: Bool
    let tint: Color
    let scope: Namespace.ID
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 14, weight: .medium))
                    .frame(width: 20).foregroundStyle(tint)
                Text(title).fontWeight(selected ? .semibold : .regular)
                Spacer(minLength: 0)
            }.padding(.horizontal, 10).frame(height: 36)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(tint.opacity(0.13))
                            .matchedGeometryEffect(id: "selection", in: scope)
                    }
                }
        }.buttonStyle(SoftButton(radius: 10))
            .animation(reduce ? nil : Motion.travel, value: selected)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct KeyHint: View {
    let keys: String
    init(_ keys: String) { self.keys = keys }
    var body: some View {
        Text(keys).font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary).fixedSize().accessibilityHidden(true)
    }
}
