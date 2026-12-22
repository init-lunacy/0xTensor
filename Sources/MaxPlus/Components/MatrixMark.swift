import SwiftUI

/// Motion lives in the mark. Streaming text, the layout and the rest of the window don't tick.
struct MatrixMark: View {
    enum Scale {
        case inline, compact, icon, feature
        var pitch: CGFloat {
            switch self {
            case .inline: 2.55
            case .compact: 1.4
            case .icon: 1.45
            case .feature: 4
            }
        }
        var width: Int { self == .icon ? 13 : 25 }
        var bounds: CGSize {
            CGSize(width: CGFloat(width) * pitch, height: CGFloat(MatrixPattern.height) * pitch)
        }
    }
    private struct Handoff {
        let id = UUID()
        let start: Date
        let source: MatrixPattern
    }
    @Environment(\.tensorTheme) private var ui
    @Environment(\.motionBudget) private var budget
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var handoff: Handoff?
    @State private var cadenceOrigin = Date()
    let motif: MatrixMotif
    let scale: Scale
    let value: Double
    let origin: MatrixMotif?
    let suspended: Bool
    let level: (@MainActor () -> Double)?

    init(
        _ motif: MatrixMotif, scale: Scale = .inline, value: Double = 0,
        origin: MatrixMotif? = nil, suspended: Bool = false, level: (@MainActor () -> Double)? = nil
    ) {
        self.motif = motif
        self.origin = origin
        self.suspended = suspended
        self.scale = scale
        self.value = value
        self.level = level
    }
    private var still: Bool { suspended || reduced || ui.motion.reduced || scene == .background }
    private func pattern(_ motif: MatrixMotif, _ instant: Date) -> MatrixPattern {
        var frame = MatrixPattern(
            motif, phase: still ? 0 : ui.motion.thinkingPhase(at: instant),
            value: still ? value : level?() ?? value)
        if !still, let handoff {
            frame.transition(
                from: handoff.source,
                fraction: instant.timeIntervalSince(handoff.start) / ui.motion.morphDuration)
        }
        return frame
    }

    var body: some View {
        Group {
            if still || (!motif.cycles && handoff == nil) {
                MatrixPlate(pattern: pattern(motif, .now), scale: scale, background: motif != .settled)
            } else {
                let interval = budget.interval(compact: scale == .compact, transitioning: handoff != nil)
                if handoff != nil {
                    TimelineView(.animation(minimumInterval: interval)) { tick in
                        MatrixPlate(pattern: pattern(motif, tick.date), scale: scale)
                    }
                } else {
                    // A periodic clock wakes only for a new dot phase. A display link
                    // would also wake on intervening display refreshes.
                    TimelineView(.periodic(from: cadenceOrigin, by: interval)) { tick in
                        MatrixPlate(pattern: pattern(motif, tick.date), scale: scale)
                    }
                }
            }
        }
        .onAppear {
            guard !still, let origin, motif.cycles || motif == .interrupted else { return }
            handoff = Handoff(start: .now, source: MatrixPattern(origin, phase: 0))
        }
        .onChange(of: motif) { before, _ in
            guard !still else {
                handoff = nil
                return
            }
            MotionTrace.event("Matrix handoff")
            let start = Date()
            handoff = Handoff(start: start, source: pattern(before, start))
        }
        .onChange(of: still) { if still { handoff = nil } }
        .onDisappear { handoff = nil }
        .task(id: handoff?.id) {
            guard let id = handoff?.id else { return }
            try? await Task.sleep(for: .seconds(ui.motion.morphDuration))
            if !Task.isCancelled, handoff?.id == id { handoff = nil }
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct MatrixPlate: View {
    let pattern: MatrixPattern
    let scale: MatrixMark.Scale
    var background = true
    var body: some View {
        Canvas { context, size in
            let pitch = scale.pitch
            var paths = Array(repeating: Path(), count: 8)
            for (index, ink) in pattern.levels.enumerated() where background || ink != 0 {
                let col = index % MatrixPattern.width - 12
                guard abs(col) <= scale.width / 2 else { continue }
                let level = Int(ink)
                let diameter = pitch * (0.36 + 0.54 * CGFloat(level) / 7)
                let x = size.width / 2 + CGFloat(col) * pitch
                let y = size.height / 2 + CGFloat(index / MatrixPattern.width - 6) * pitch
                paths[level].addEllipse(
                    in: CGRect(
                        x: x - diameter / 2, y: y - diameter / 2,
                        width: diameter, height: diameter))
            }
            for level in paths.indices {
                context.opacity = 0.16 + 0.84 * Double(level) / 7
                context.fill(paths[level], with: .foreground)
            }
        }
        .frame(width: scale.bounds.width, height: scale.bounds.height)
        .accessibilityHidden(true)
    }
}
