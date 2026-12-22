#if DEBUG
import SwiftUI

extension EnvironmentValues {
    @Entry var traceOwner: UUID? = nil
}

struct ReplyTrace {
    enum Stage: String, CaseIterable {
        case encoding = "Encode request", trust = "Verify listener", headers = "HTTP headers"
        case first = "First answer byte", published = "Publish to chat", layout = "First layout"
        case finish = "Response finished"
    }
    let owner: UUID
    let start = CACurrentMediaTime()
    var marks: [Stage: Double] = [:]
    var steps: [Turn.Step] = []
    var gaps: [Double] = []
    var late = 0
    var speed: Double?
    var markdown = 0.0
    var syntax = 0.0
    var renders = 0
    var p95: Double? {
        guard !gaps.isEmpty else { return nil }
        return gaps.sorted()[Int(Double(gaps.count - 1) * 0.95)]
    }
}

/// Store timings and fixed activity categories only. Never retain messages, URLs or tool arguments.
@MainActor final class TraceSession: NSObject {
    static let shared = TraceSession()
    private var visible = false
    private var link: CADisplayLink?
    private var previous = 0.0
    private(set) var current: ReplyTrace?
    private(set) var baseline: ReplyTrace?

    func attach() { visible = true }
    func clear() {
        link?.invalidate()
        link = nil
        previous = 0
        current = nil
        baseline = nil
    }
    func detach() { visible = false; clear() }
    func pin() {
        if current?.marks[.finish] != nil { baseline = current }
    }

    func begin(_ id: UUID) {
        guard visible else { return }
        current = ReplyTrace(owner: id)
        previous = 0
        link?.invalidate()
        link = NSScreen.main?.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func tick(_ clock: CADisplayLink) {
        let now = CACurrentMediaTime()
        defer { previous = now }
        guard previous > 0 else { return }
        let gap = now - previous
        if current?.gaps.count == 1800 { current?.gaps.removeFirst(300) }
        current?.gaps.append(gap * 1000)
        if gap > 1.5 * max(clock.targetTimestamp - clock.timestamp, 1 / 60.0) { current?.late += 1 }
    }

    func mark(_ stage: ReplyTrace.Stage, _ id: UUID, at time: Double = CACurrentMediaTime()) {
        guard current?.owner == id, current?.marks[stage] == nil, let start = current?.start else { return }
        current?.marks[stage] = (time - start) * 1000
        if stage == .finish { link?.invalidate(); link = nil }
    }
    func update(_ turn: Turn) {
        guard current?.owner == turn.id else { return }
        current?.steps = Array((turn.steps ?? []).suffix(32))
        current?.speed = turn.speed
        if !turn.answer.isEmpty { mark(.published, turn.id) }
    }
    func measured<T>(_ owner: UUID?, operation: () -> T) -> T {
        guard let owner, current?.owner == owner else { return operation() }
        let start = CACurrentMediaTime()
        let result = operation()
        current?.markdown += (CACurrentMediaTime() - start) * 1000
        current?.renders += 1
        return result
    }
    func highlighted(_ owner: UUID?, since start: Double) {
        guard let owner, current?.owner == owner else { return }
        current?.syntax += (CACurrentMediaTime() - start) * 1000
    }
}
#endif
