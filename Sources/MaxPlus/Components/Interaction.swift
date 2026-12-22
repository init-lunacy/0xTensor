import SwiftUI

struct RailSurface: View {
    @Environment(\.tensorTheme) private var ui
    var body: some View {
        InterfaceTheme.rail.overlay(alignment: .trailing) {
            if ui.increasedContrast { Rectangle().fill(ui.border).frame(width: 1) }
        }.allowsHitTesting(false)
    }
}

extension EnvironmentValues {
    @Entry var selectionTrack: Namespace.ID? = nil
}

private struct RailTrack: ViewModifier {
    @Namespace private var track
    func body(content: Content) -> some View { content.environment(\.selectionTrack, track) }
}

extension View {
    func railTrack() -> some View { modifier(RailTrack()) }
}

/// Restrict matched geometry to the ink. Labels and destination panes switch synchronously.
private struct RowSelection: ViewModifier {
    @Environment(\.tensorTheme) private var ui
    @Environment(\.selectionTrack) private var track
    let selected: Bool
    let hover: Bool
    let showsStroke: Bool
    func body(content: Content) -> some View {
        content.background {
            RoundedRectangle(cornerRadius: ui.corner(.row))
                .fill(selected ? ui.selection : hover ? ui.hover : .clear)
                .overlay(alignment: .leading) {
                    Group {
                        if selected && showsStroke {
                            if let track, !ui.motion.reduced {
                                Capsule().fill(ui.accent).frame(width: 2, height: 14)
                                    .matchedGeometryEffect(id: "selection", in: track)
                                    .transition(.identity)
                            } else {
                                SelectionStroke().transition(.identity)
                            }
                        }
                    }.animation(ui.motion.selection, value: selected)
                }
                .allowsHitTesting(false)
        }.animation(showsStroke ? nil : ui.motion.selection, value: selected)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private struct SelectionStroke: View {
        @Environment(\.tensorTheme) private var ui
        @State private var visible = false
        var body: some View {
            Capsule().fill(ui.accent).frame(width: 2, height: 14)
                .scaleEffect(y: visible || ui.motion.reduced ? 1 : 0.15)
                .onAppear { withAnimation(ui.motion.selection) { visible = true } }
        }
    }
}

extension View {
    func railSelection(_ selected: Bool, hover: Bool = false, showsStroke: Bool = true) -> some View {
        modifier(RowSelection(selected: selected, hover: hover, showsStroke: showsStroke))
    }
}

struct RailButton: View {
    @Environment(\.tensorTheme) private var ui
    let title: String
    let icon: String
    let selected: Bool
    var hint: String?
    var compact = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: ui.layout.gap) {
                Image(systemName: icon).font(.system(size: compact ? ui.type.detail : ui.type.symbol))
                    .frame(width: 15).foregroundStyle(selected ? ui.accent : InterfaceTheme.muted)
                Text(title).font(.system(size: compact ? ui.type.detail : ui.type.control, weight: selected ? .medium : .regular))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let hint { KeyHint(hint) }
            }.padding(.horizontal, ui.layout.inset).frame(height: compact ? ui.layout.utilityRow : ui.layout.railRow)
                .railSelection(selected)
        }.buttonStyle(SoftButton(.row)).help(title).shortcutPulse(hint ?? "")
    }
}

struct KeyHint: View {
    @Environment(\.tensorTheme) private var ui
    let keys: String
    init(_ keys: String) { self.keys = keys }
    var body: some View {
        Text(keys).font(ui.type.metricLabel).foregroundStyle(InterfaceTheme.muted)
            .fixedSize().accessibilityHidden(true)
    }
}

/// Shared by the gallery and the live sidebar. A drag commits the preference only on release.
struct RailDivider: View {
    @Environment(\.tensorTheme) private var ui
    @Binding var width: Double
    @Binding var translation: CGFloat
    let baseline: CGFloat
    @State private var over = false
    static func bounded(_ width: CGFloat) -> CGFloat {
        let range = InterfaceTheme.Layout.sidebarRange
        guard width.isFinite else { return InterfaceTheme.Layout.sidebar }
        return min(range.upperBound, max(range.lowerBound, width))
    }
    var body: some View {
        Color.clear.frame(width: 8).contentShape(Rectangle())
            .overlay {
                Rectangle().fill(ui.accent.opacity(over || translation != 0 ? 0.45 : 0)).frame(width: 2)
            }
            .onHover { entered in
                over = entered
                if entered { NSCursor.resizeLeftRight.set() } else { NSCursor.arrow.set() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { gesture in
                        let next = Detent.width(width + gesture.translation.width, home: baseline)
                        if next == baseline && width + translation != baseline { Detent.feedback() }
                        translation = next - width
                    }
                    .onEnded { _ in
                        width = Self.bounded(width + translation)
                        translation = 0
                    }
            )
            .onTapGesture(count: 2) { withAnimation(ui.motion.travel) { width = baseline } }
            .onDisappear {
                translation = 0
                if over { NSCursor.arrow.set() }
            }
            .help("Drag to resize. Double-click to reset.")
            .accessibilityElement().accessibilityLabel("Sidebar width")
            .accessibilityValue("\(Int(Self.bounded(width))) points")
            .accessibilityAdjustableAction { value in
                width = Self.bounded(width + (value == .increment ? 8 : -8))
            }
    }
}
