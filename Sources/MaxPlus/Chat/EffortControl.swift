import SwiftUI

/// The composer changes the next turn.
struct EffortControl: View {
    @Environment(\.tensorTheme) private var ui
    @Binding var selection: Effort
    var staged = false
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 5) {
                ControlSymbol(selection.icon, size: ui.type.detail)
                Text(selection.label).font(ui.type.annotation).contentTransition(.opacity)
                ControlSymbol("chevron.down", size: ui.type.micro)
                    .rotationEffect(.degrees(open && !ui.motion.reduced ? 180 : 0))
            }
            .padding(.horizontal, 6).frame(height: ui.layout.menu)
            .background(open ? ui.selection : .clear, in: .rect(cornerRadius: ui.corner(.control)))
        }
        .buttonStyle(SoftButton())
        .accessibilityLabel("Thinking effort").accessibilityValue(selection.label)
        .help("Thinking effort")
        .animation(ui.motion.reveal, value: selection)
        .animation(ui.motion.reveal, value: open)
        .popover(isPresented: $open, arrowEdge: .top) {
            EffortOptions(selection: $selection, staged: staged) { open = false }
        }
    }
}

struct EffortOptions: View {
    @Environment(\.tensorTheme) private var ui
    @Binding var selection: Effort
    let staged: Bool
    let close: () -> Void
    @Namespace private var marker
    @FocusState private var focused: Effort?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Thinking effort").font(ui.type.controlTitle).padding(ui.layout.small)
            ForEach(Effort.allCases) { level in
                Button {
                    if selection == level { close(); return }
                    withAnimation(ui.motion.selection) { selection = level } completion: { close() }
                } label: {
                    HStack(spacing: ui.layout.gap) {
                        ControlSymbol(level.icon)
                        Text(level.label).font(.system(size: ui.type.control))
                        Spacer()
                        if selection == level {
                            ControlSymbol("checkmark", size: ui.type.detail)
                                .matchedGeometryEffect(id: "tick", in: marker)
                        }
                    }.padding(.horizontal, ui.layout.small).frame(height: ui.layout.railRow)
                        .background {
                            if selection == level {
                                RoundedRectangle(cornerRadius: ui.corner(.control)).fill(ui.selection)
                                    .matchedGeometryEffect(id: "row", in: marker)
                            }
                        }
                }
                .buttonStyle(SoftButton()).focused($focused, equals: level)
                .accessibilityAddTraits(level == selection ? .isSelected : [])
            }
            Divider().padding(.vertical, 4)
            Text(staged ? "Takes effect when you apply this profile." : "Applies to your next message.")
                .font(.system(size: ui.type.detail)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).padding(ui.layout.tight)
        }
        .padding(ui.layout.small).frame(width: 216)
        .onAppear { focused = selection }
        .onMoveCommand { direction in
            guard direction == .up || direction == .down,
                  let index = Effort.allCases.firstIndex(of: focused ?? selection) else { return }
            let count = Effort.allCases.count
            focused = Effort.allCases[(index + (direction == .up ? -1 : 1) + count) % count]
        }
        .onExitCommand(perform: close)
    }
}
