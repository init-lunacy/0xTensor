import SwiftUI

struct Welcome: View {
    @Environment(Workspace.self) var store
    @Environment(\.accessibilityReduceMotion) var reduce
    @State private var shown = false
    @State private var greeting = true
    @State private var hovering = false
    var body: some View {
        VStack(spacing: 17) {
            Bloom(size: 72, active: store.engine.loading || greeting || hovering)
                .onHover { hovering = $0 }
                .task {
                    try? await Task.sleep(for: .seconds(2.6))
                    greeting = false
                }
                .shadow(color: .iris.opacity(0.15), radius: 16, y: 6)
            Text(store.temporary ? "Temporary chat" : "How can I help?")
                .font(.system(size: 36, weight: .semibold, design: .rounded)).tracking(-0.95)
        }.opacity(shown ? 1 : 0.35).offset(y: shown ? 0 : 7)
            .onAppear { withAnimation(reduce ? nil : .smooth(duration: 0.44)) { shown = true } }
    }
}
struct Suggestions: View {
    let visible: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(Workspace.self) var store
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { choices }
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    writing
                    coding
                }
                HStack(spacing: 10) {
                    ideas
                    file
                }
            }
        }.allowsHitTesting(visible).accessibilityHidden(!visible).disabled(!visible)
    }
    @ViewBuilder private var choices: some View {
        writing
        coding
        ideas
        file
    }
    private var writing: some View {
        prompt("Write", "pencil.line", .orange, "Help me write ")
    }
    private var coding: some View {
        prompt("Code", "chevron.left.forwardslash.chevron.right", .blue, "Help me build ")
    }
    private var ideas: some View {
        prompt("Brainstorm", "lightbulb", .iris, "Brainstorm ideas for ")
    }
    private var file: some View {
        Button {
            store.pick()
        } label: {
            chip("Analyze a file", "doc.text.magnifyingglass", .teal)
        }.buttonStyle(SoftButton(radius: 18))
    }
    private func prompt(_ label: String, _ icon: String, _ color: Color, _ text: String) -> some View {
        Button {
            store.draft.text = text
            store.focusTicket += 1
        } label: {
            chip(label, icon, color)
        }.buttonStyle(SoftButton(radius: 18))
    }
    private func chip(_ label: String, _ icon: String, _ color: Color) -> some View {
        let index = ["Write", "Code", "Brainstorm", "Analyze a file"].firstIndex(of: label) ?? 0
        return HStack(spacing: 7) {
            Image(systemName: icon).foregroundStyle(color).font(.system(size: 14, weight: .medium))
            Text(label).font(.system(size: 13, weight: .medium))
        }
        .fixedSize().padding(.horizontal, 14).frame(height: 35).background(
            .regularMaterial, in: Capsule()
        )
        .overlay { Capsule().stroke(.primary.opacity(0.09)) }
        .opacity(visible ? 1 : 0)
        .offset(y: visible || reduce ? 0 : -7)
        .scaleEffect(visible || reduce ? 1 : 0.95)
        .animation(
            reduce
                ? nil
                : .smooth(duration: visible ? 0.24 : 0.17)
                    .delay(Double(visible ? index : 3 - index) * 0.023), value: visible)
    }
}
