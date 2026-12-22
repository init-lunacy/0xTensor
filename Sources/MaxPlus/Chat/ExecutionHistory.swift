import SwiftUI

/// Observed event intervals, not estimates of server compute or wall-clock timestamps.
/// Old turns can have actions without intervals. Never synthesize durations for those.
extension Turn {
    mutating func observe(_ kind: Work, at time: Double, failed: Bool = false) {
        guard state == .sending, answer.isEmpty, time.isFinite, time >= 0 else { return }
        if let last = steps?.last, last.duration == nil, last.work == kind, !failed { return }
        closeStep(at: time, failed: failed)
        if steps == nil { steps = [] }
        guard (steps?.count ?? 0) < 128 else { return }
        steps?.append(Step(work: kind, start: time))
    }

    mutating func closeStep(at time: Double, failed: Bool = false) {
        guard let last = steps?.last, last.duration == nil, time.isFinite, time >= last.start,
            let i = steps?.indices.last
        else { return }
        steps?[i].duration = time - last.start
        steps?[i].failed = failed
    }
}

extension Turn.Work {
    var mark: MatrixMotif {
        switch self {
        case .thinking: .thinking
        case .search: .search
        case .reading: .reading
        case .image: .image
        case .memory: .memory
        case .code: .code
        case .tool: .tool
        }
    }
    var label: String {
        switch self {
        case .thinking: "Thinking"
        case .search: "Searching"
        case .reading: "Reading sources"
        case .image: "Processing image"
        case .memory: "Checking memory"
        case .code: "Running Python"
        case .tool: "Calculating"
        }
    }
}

struct ExecutionHistory: View {
    @Environment(\.tensorTheme) private var ui
    let steps: [Turn.Step]
    let state: Turn.State

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                let live = state == .sending && step.duration == nil
                let failed = step.failed || (step.duration == nil && state == .failed)
                HStack(spacing: ui.layout.small) {
                    ZStack {
                        if live {
                            MatrixMark(step.work.mark, scale: .compact)
                        } else {
                            MatrixPlate(
                                pattern: MatrixPattern(step.work.mark, phase: 0.17), scale: .compact,
                                background: false)
                        }
                    }.frame(width: 36)
                    Text(step.work.label).font(.callout.weight(.medium))
                    Spacer()
                    if failed { Text("Interrupted").foregroundStyle(.orange) }
                    if let elapsed = step.duration {
                        Text(elapsed < 0.01 ? "<0.01 s" : String(format: "%.2f s", elapsed))
                            .font(ui.type.metricLabel).monospacedDigit()
                    } else if !live && !failed {
                        Text(state == .stopped ? "Stopped" : "Time unavailable")
                    }
                }.frame(minHeight: 26).accessibilityElement(children: .combine)
                if index < steps.count - 1 {
                    Rectangle().fill(ui.accent.opacity(0.25)).frame(width: 1, height: 9)
                        .padding(.leading, 18).transition(.scale(scale: 0.01, anchor: .top))
                }
            }
        }.foregroundStyle(.secondary)
            .animation(ui.motion.feedback, value: steps.count)
            .help("Time between observed activity changes, including transport and scheduling.")
    }
}
