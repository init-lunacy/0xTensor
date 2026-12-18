import Foundation

/// Offline challenger. Only pilot measurements and their parameter vectors
/// are visible to the stopping decision. Calibration is separate from promotion.
struct StopProbe: Encodable {
    let weakTime, weakScore, weakBoth, lowContrast: Bool
    let instance: Int
    let terrain: String

    init(_ run: Campaign, space: ParameterSpace, instance: Int, terrain: String) {
        let rows = Array(run.measured.filter { $0.eligible(run.plan.goals) }.suffix(48))
        let times = rows.map(\.seconds).sorted()
        let varies = times.count >= 12 && times.last! > 1.02 * times.first!
        lowContrast = varies && times.first! > 0.80 * times[times.count / 2]
        weakTime = Predictability.uncertain(rows, space: space)
        weakScore = varies && !Predictability.predictable(rows, space, run.plan.goals)
        weakBoth = weakScore && weakTime
        self.instance = instance
        self.terrain = terrain
    }

}
