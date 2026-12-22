import Foundation

struct TuneDecision: Codable, Sendable {
    let outcome: ProofResult.Outcome
    let reason: String
    let stop: TuneIntent.Stop
    let screens: [TuneScreen]
    let finalist: Int?
    let threshold: Double
    let effects: [TuneComparison]

    static func evaluate(_ run: Campaign, chosen: Int?, floor: Double, screens: [TuneScreen],
                         stop: TuneIntent.Stop) -> Self {
        var effects = [TuneComparison]()
        func decision(_ outcome: ProofResult.Outcome, _ reason: String, _ cause: TuneIntent.Stop? = nil) -> Self {
            Self(outcome: outcome, reason: reason, stop: cause ?? stop, screens: screens,
                 finalist: chosen, threshold: floor, effects: effects)
        }
        guard let intent = run.plan.intent, run.finished, stop == .covered || stop == .reserved else {
            return decision(.uncertain, stop.rawValue)
        }
        let policy = intent.preferences
        guard let chosen else {
            if stop == .reserved { return decision(.uncertain, "The budget left alternatives untested.") }
            return decision(.keep, "No eligible improvement on the eight screening tasks. Saved \(intent.confirmations.count * Stage.final.replyCount) replies.")
        }
        let finalists = run.at(.final).map(\.result)
        guard let start = run.at(.opening).first?.result, let end = run.at(.closing).first?.result,
              finalists.count == (intent.reverseLaunch ? 2 : 1),
              finalists.allSatisfy({ $0.trial == intent.trials[chosen] }) else {
            return decision(.uncertain, "Too little time for a complete confirmation.", .budget)
        }
        guard policy.canMeasure(start), policy.canMeasure(end), finalists.allSatisfy(policy.canMeasure) else {
            return decision(.uncertain, "Required measurements are missing.", .incomplete)
        }
        guard policy.stable(start,end) else {
            return decision(.uncertain, "The two reference runs disagree by more than 15%.", .drift)
        }
        if intent.reverseLaunch && !policy.stable(finalists[0], finalists[1]) {
            return decision(.uncertain, "The two finalist launches disagree by more than 15%.", .drift)
        }
        effects = finalists.flatMap { final in
            [start,end].compactMap { TuneComparison.measure(final, against: $0, plan: run.plan) }
        }
        guard effects.count == 2 * finalists.count else { return decision(.uncertain, "Could not align both controls.", .incomplete) }
        if let reason = effects.compactMap(\.violation).first { return decision(.keep, reason) }
        if effects.contains(where: { $0.upper <= floor }) {
            return decision(.keep, "The improvement fell below the required margin.")
        }
        guard effects.allSatisfy({ $0.lower > floor && $0.completionCostUpper <= Double(policy.slowdown) / 100 }) else {
            return decision(.uncertain, "Gain or completion bounds overlap the chosen limit.")
        }
        if policy.memory > 0 {
            return decision(.uncertain, intent.reverseLaunch
                ? "Peak is diagnostic. The forward and reverse-order launches provide two peaks per setting."
                : "Peak is diagnostic. A fresh reverse-order launch series is required.")
        }
        guard intent.diagnosticOnly != true, !intent.isSplash || intent.calibration == TuneCalibration.revision else {
            return decision(.uncertain, "Diagnostic measurements require a fresh normal-pressure comparison.")
        }
        guard TuneCalibration.supports(policy, calibration: intent.calibration) else {
            return decision(.uncertain, "Promising measured result. This objective still needs independent calibration.")
        }
        return decision(.improved, "Both controls passed on Studio 106 with \(intent.scope).")
    }
}

extension TuneCalibration {
    /// Additional metric combinations stay diagnostic until the independent
    /// scenario checks and repeated hardware controls cover their boundaries.
    static func supports(_ policy: TunePreferences, calibration: String = revision) -> Bool {
        guard policy.alternateRoute == nil, policy.minimumGain == 3, policy.memory == 0 else { return false }
        if policy.completion > 0 && policy.firstText == 0 && policy.quality == 0 && policy.lossPoints == 0 && policy.slowdown == 0 {
            return true
        }
        guard calibration == revision, policy.slowdown == 0, policy.lossPoints == 0 else { return false }
        return [[40,20,40,0], [50,50,0,0], [20,0,80,0]].contains(policy.weights)
    }
}
