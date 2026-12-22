import SwiftUI

struct Welcome: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) var store
    private var textured: Bool {
        store.draft.text.isEmpty && store.draft.uploads.isEmpty && !store.importing && !store.busy
            && !store.catalog.busy && !store.setup.running
            && !store.voice.active && !store.engine.status.state.busy
    }
    var body: some View {
        ViewThatFits(in: .vertical) {
            greeting(size: 196)
            greeting(size: 112)
            greeting(size: 0)
            Color.clear.frame(height: 0)
        }
    }
    private func greeting(size: CGFloat) -> some View {
        VStack(spacing: 14) {
            if size > 0 {
                let state = EngineBloomState(
                    store.engine.status, thinking: store.presence.waitingForReply)
                WelcomeBloom(size: size, state: state, textured: textured)
                if state.pressure {
                    Label("Memory pressure", systemImage: "memorychip")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(store.temporary ? "Temporary chat" : "What’s on your mind?")
                .font(.system(size: ui.type.welcome, weight: .semibold))
                .tracking(-0.85)
        }.fixedSize(horizontal: false, vertical: true)
    }
}

struct Suggestions: View {
    let visible: Bool
    @Environment(Workspace.self) private var store
    var body: some View {
        SuggestionStrip(visible: visible) { prompt in
            if let prompt {
                store.draft.text = prompt
                store.focusTicket += 1
            } else {
                store.pick()
            }
        }
    }
}

struct SuggestionStrip: View {
    @Environment(\.tensorTheme) private var ui
    let visible: Bool
    let choose: (String?) -> Void

    private enum Choice: Int, CaseIterable {
        case write, code, ideas, file
        var content: (title: String, symbol: String, prompt: String?) {
            switch self {
            case .write: ("Write", "pencil.line", "Help me write ")
            case .code: ("Code", "chevron.left.forwardslash.chevron.right", "Help me build ")
            case .ideas: ("Brainstorm", "lightbulb", "Brainstorm ideas for ")
            case .file: ("Analyze a file", "doc.text.magnifyingglass", nil)
            }
        }
    }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: ui.layout.gap) {
                ForEach(Choice.allCases, id: \.self) { chip($0) }
            }
            VStack(spacing: ui.layout.small) {
                HStack(spacing: ui.layout.gap) {
                    chip(.write)
                    chip(.code)
                }
                HStack(spacing: ui.layout.gap) {
                    chip(.ideas)
                    chip(.file)
                }
            }
        }.allowsHitTesting(visible).accessibilityHidden(!visible).disabled(!visible)
    }

    private func chip(_ item: Choice) -> some View {
        let content = item.content
        return Button {
            choose(content.prompt)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: content.symbol).foregroundStyle(InterfaceTheme.muted).font(
                    .system(size: 11, weight: .medium))
                Text(content.title).font(.system(size: ui.type.detail, weight: .regular))
            }
            .fixedSize().padding(.horizontal, 9).frame(height: ui.layout.icon)
            .tensorSurface(.control, fill: Color.clear, border: ui.border)
        }
        .buttonStyle(SoftButton())
        .modifier(ResolveMask(fraction: visible ? 1 : 0, pixels: !ui.motion.reduced))
        .offset(y: visible ? 0 : ui.motion.chipOffset)
        .animation(
            ui.motion.suggestion(visible: visible, index: item.rawValue, count: Choice.allCases.count),
            value: visible)
    }
}
