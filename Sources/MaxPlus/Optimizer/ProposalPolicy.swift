import Foundation

extension Array where Element == PilotObservation {
    var conflicted: Bool {
        guard count >= 5 else { return false }
        let m = Double(count)
        let t = reduce(0.0) { $0 + $1.seconds } / m
        let h = reduce(0.0) { $0 + Double($1.hits) } / m
        var cross = 0.0
        var vt = 0.0
        var vh = 0.0
        for item in self {
            let a = item.seconds - t
            let b = Double(item.hits) - h
            cross += a * b
            vt += a * a
            vh += b * b
        }
        return cross > 0.18 * sqrt(vt * vh)
    }
}

/// Pilots provide only eight binary labels but continuous timing measurements.
/// Estimate the two parts separately and retain the user's original utility for
/// every protected decision. The coefficients are fixed before evaluation.
struct ProposalPolicy {
    let reference: PilotObservation
    let leader: PilotObservation
    let referenceScore, best, qualityWeight: Double
    let opposition, widening: Bool

    init(
        _ goals: Experiment, reference: PilotObservation, leader: PilotObservation,
        eligible: [PilotObservation], widening: Bool
    ) {
        self.reference = reference
        self.leader = leader
        referenceScore = reference.preference(goals)
        best = leader.preference(goals)
        qualityWeight =
            Double(goals.quality)
            / Double(
                goals.quality + goals.latency + goals.firstText + goals.memory + (goals.throughput ?? 0))
        self.widening = widening
        opposition = eligible.conflicted
    }

    func priority(_ estimate: FactorModel.Prediction, original: Double, iteration: Int, nearby: Bool)
        -> Double
    {
        guard qualityWeight < 1 else { return original }
        let qDelta = estimate.quality - Double(reference.hits) / 8
        let otherGain = estimate.gain - referenceScore - qualityWeight * qDelta
        let risk = max(0, -qDelta - 0.03)
        let uncertainty = estimate.unexplained
        if opposition {
            // Sample near the boundary of simultaneous improvements.
            let potential = max(0, otherGain) + max(0, qDelta * qualityWeight)
            return 0.12 + (potential - 1.8 * max(0, -otherGain) - 0.65 * risk) + 0.07 * uncertainty
        }
        let adjusted = estimate.gain - qualityWeight * (estimate.quality - Double(leader.hits) / 8) * 0.8
        let smooth =
            0.14 + max(-0.11, adjusted - best) + 0.105 * uncertainty - 0.12
            * max(0, -qDelta - 0.12 * uncertainty)
        let joint = original + 0.8 * min(0.08, otherGain) - 0.45 * risk
        var value = 0.55 * smooth + 0.45 * joint
        if !widening && nearby { value += 0.012 }
        if widening && iteration <= 5 { value += 0.03 * uncertainty }
        return value
    }
}
