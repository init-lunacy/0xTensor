import SwiftUI

/// Timings apply to presentation only. Never speed up user reading time or a service timeout.
struct InterfaceMotion: Equatable, Sendable {
    let reduced: Bool
    private let scale: Double
    init(choice: InterfaceChoices.Motion, systemReduced: Bool) {
        reduced = systemReduced || choice == .reduced
        scale = choice == .brisk ? 0.72 : 1
    }
    private func smooth(_ duration: Double) -> Animation? {
        reduced ? nil : .smooth(duration: duration * scale)
    }
    private func spring(_ duration: Double) -> Animation? {
        reduced ? nil : .spring(duration: duration * scale, bounce: 0.08)
    }
    var touch: Animation? { smooth(0.095) }
    var reveal: Animation? { smooth(0.16) }
    var travel: Animation? { spring(0.21) }
    var toast: Animation? { smooth(0.18) }
    // Precision handles direct manipulation. Bloom handles one-shot state changes.
    // A repeating matrix clock belongs only to a visible, ongoing operation.
    var morphDuration: Double { reduced ? 0 : 0.32 * scale }
    // The wording clears the center before the last pixels settle.
    var replyRoll: Animation? { reduced ? nil : .smooth(duration: morphDuration * 0.78) }
    var replyFold: Animation? { reduced ? nil : .smooth(duration: morphDuration) }
    var bloom: Animation? { smooth(0.38) }
    var feedback: Animation? { smooth(0.22) }
    var menuInterval: TimeInterval { 1.0 / 8 }
    func arrival(_ index: Int) -> Animation? {
        smooth(0.14)?.delay(Double(min(6, max(0, index))) * 0.016 * scale)
    }
    var relocate: Animation? { spring(0.31) }
    var unfold: Animation? { smooth(0.34) }
    var thinkingPeriod: TimeInterval { 3.6 * scale }
    func thinkingPhase(at date: Date) -> Double {
        guard !reduced else { return 0 }
        return date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: thinkingPeriod)
            / thinkingPeriod
    }
    var onboarding: Animation? { spring(0.36) }
    var presence: Animation? { smooth(0.16) }
    var progress: Animation? { smooth(0.14) }
    var panelDuration: Double { reduced ? 0 : 0.18 * scale }
    var selection: Animation? { smooth(0.14) }
    var petalTurn: Animation? { reduced ? nil : .easeInOut(duration: 0.88 * scale) }
    var petalHover: Animation? { smooth(0.34) }
    var petalOpen: Animation? { reduced ? nil : .easeOut(duration: 0.61 * scale) }
    var chipOffset: CGFloat { reduced ? 0 : -3 }
    func suggestion(visible: Bool, index: Int, count: Int) -> Animation? {
        let order = visible ? index : max(0, count - index - 1)
        return smooth(visible ? 0.22 : 0.19)?.delay(Double(order) * 0.018 * scale)
    }
    var widgetAssembly: Animation? { reduced ? nil : .easeInOut(duration: 0.22 * scale) }
    var widgetChange: Animation? { reduced ? nil : .easeInOut(duration: 0.2 * scale) }
    var chart: Animation? { reduced ? nil : .easeOut(duration: 0.35 * scale) }
    func widgetItem(_ index: Int) -> Animation? {
        reduced ? nil : .easeOut(duration: 0.28 * scale).delay(Double(index) * 0.035 * scale)
    }
    func slide(from edge: Edge) -> AnyTransition {
        reduced ? .identity : .opacity.combined(with: .move(edge: edge))
    }
    static let copyLifetime = Duration.milliseconds(1200)
    static func completionLifetime(failed: Bool) -> Duration { .seconds(failed ? 5 : 2.4) }
}
