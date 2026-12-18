import Foundation

/// Veto a proposed early stop if the model cannot predict relative timing
/// on held-out configurations. Only eligible pilot observations enter here.
enum Predictability {
    static func uncertain(_ eligible: [PilotObservation], space: ParameterSpace) -> Bool {
        let rows = Array(eligible.suffix(48))
        guard rows.count >= 12, let high = rows.map(\.seconds).max(),
            let low = rows.map(\.seconds).min(), high > 1.02 * low
        else { return false }
        var latency = Experiment()
        latency.quality = 0
        latency.memory = 0
        latency.firstText = 0
        latency.latency = 100
        return !predictable(rows, space, latency)
    }

    // Four interleaved folds. Demand a 25% error reduction relative to a
    // constant fitted on the same training fold before trusting a plateau.
    static func predictable(_ data: [PilotObservation], _ space: ParameterSpace, _ goals: Experiment)
        -> Bool
    {
        var regression = 0.0
        var constant = 0.0
        for fold in 0..<4 {
            let training = data.indices.filter { $0 % 4 != fold }.map { data[$0] }
            let model = FactorModel(training, space: space, goals: goals, interaction: 0.15)
            for i in data.indices where i % 4 == fold {
                let row = data[i]
                let value = row.preference(goals)
                let estimate = model.predict(space.features(row.index)).gain
                regression += pow(value - estimate, 2)
                constant += pow(value - model.baseScore, 2)
            }
        }
        return regression < 0.75 * constant
    }
}
