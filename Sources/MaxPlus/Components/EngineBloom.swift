import SwiftUI

/// The visual state comes from the same snapshot as the adjacent engine label.
struct EngineBloomState: Equatable {
    let phase: EngineStatus.State
    let pressure: Bool
    let thinking: Bool

    init(_ status: EngineStatus, thinking: Bool = false) {
        phase = status.state
        pressure = ["warning", "critical"].contains(status.stats?.memory_pressure.lowercased() ?? "")
        self.thinking = phase == .ready && thinking
    }
    var fill: Double {
        switch phase {
        case .ready: 1
        default: 0
        }
    }
}

/// Small-scale counterpart of the ten-petal print. A single sweep follows active
/// loading. An alignment turn is triggered once at readiness, including wakeups.
struct EngineBloom: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(\.motionBudget) private var budget
    @Environment(\.scenePhase) private var scene
    let state: EngineBloomState
    var size: CGFloat = 28
    @State private var turns = 0.0
    var body: some View {
        let animate = !ui.motion.reduced && scene != .background
        let sweeping = state.phase.busy && animate
        ZStack {
            TimelineView(
                .animation(
                    minimumInterval: budget.interval(compact: true, transitioning: false),
                    paused: !sweeping)
            ) { tick in
                BloomGlyph(
                    fill: state.fill,
                    sweep: state.phase.busy ? (sweeping ? ui.motion.thinkingPhase(at: tick.date) : 0) : nil
                )
                .rotationEffect(.radians(turns * BloomPlate.pitch))
                .scaleEffect(state.thinking ? 0.32 : state.pressure ? 0.84 : 1)
                .opacity(state.thinking ? 0 : 1)
            }
            if state.thinking {
                MatrixMark(.thinking, scale: .compact)
                    .scaleEffect(min(1, size / 35))
                    .transition(animate ? .scale(scale: 0.5).combined(with: .opacity) : .identity)
            }
        }
        .frame(width: size, height: size)
        .foregroundStyle(state.phase == .failed || state.pressure ? Color.orange : ui.accent)
        .animation(animate ? ui.motion.unfold : nil, value: state)
        .onChange(of: state.phase) { _, next in
            if next == .ready && animate { withAnimation(ui.motion.petalOpen) { turns += 1 } }
        }
        .accessibilityHidden(true)
    }
}
