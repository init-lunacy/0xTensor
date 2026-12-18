import Foundation

/// Paired synthetic experiments with known effects. The benchmark supplies
/// measurements only. The estimate and advancement rule are production code.
enum Calibration {
    struct Result: Encodable {
        let condition: String
        let experiments, covered, firstOrderFaster, consistentGains: Int
        let truePercent, medianPercent: Double
    }
    static func run() throws -> [Result] {
        var options = StudioOptions.current
        options.backends = [.tuned]
        options.axes = [.routing]
        let space = try ParameterSpace(options)
        let a = try space.trial(0)
        let b = try space.trial(1)
        let scenarios: [(String, Double, Double, Bool)] = [
            ("null", 1, 0, false), ("warming", 1, -0.12, false), ("slowing", 1, 0.12, false),
            ("small", 0.95, 0, false), ("clear", 0.8, 0, false), ("clearWithDrift", 0.8, 0.12, false),
            ("slower", 1.15, -0.12, false), ("oneLostAnswer", 0.8, 0, true),
        ]
        let total = 4096
        return try scenarios.map { name, ratio, drift, loss in
            var hits = 0
            var first = 0
            var changed = 0
            var estimates = [Double]()
            let truth = (ratio - 1) * 100
            for block in 0..<total {
                var rng = StudioRandom(state: Landscape.hash(UInt64(block) + 720017))
                var orders = [(TrialResult, TrialResult)]()
                for pass in 0..<2 {
                    var x = TrialResult(trial: a)
                    var y = TrialResult(trial: b)
                    for question in 0..<8 {
                        let cost = 0.5 + Double(rng.pick(4500)) / 1000
                        let noise = (Double(rng.pick(100001)) / 100000 - 0.5) * 0.36
                        let logChange = log(ratio) + (pass == 0 ? drift : -drift) + noise
                        func sample(_ seconds: Double, correct: Bool = true) -> TrialSample {
                            .init(
                                prompt: "item-\(question)", pass: 0, correct: correct, seconds: seconds,
                                firstText: seconds / 4, peakGiB: 14, decodeRate: 60, thermal: "nominal")
                        }
                        x.samples.append(sample(cost))
                        y.samples.append(
                            sample(cost * exp(logChange), correct: !(loss && pass == 0 && question == 0))
                        )
                    }
                    orders.append((x, y))
                }
                guard let estimate = PairedEstimate(orders: orders, goals: Experiment()) else {
                    throw AppFailure("Missing paired calibration")
                }
                if orders[0].1.total < orders[0].0.total { first += 1 }
                let band = estimate.timePercent
                estimates.append(band.median)
                if band.lower <= truth && truth <= band.upper { hits += 1 }
                if estimate.consistentGain { changed += 1 }
            }
            return Result(
                condition: name, experiments: total, covered: hits, firstOrderFaster: first,
                consistentGains: changed, truePercent: truth,
                medianPercent: TrialResult.middle(estimates))
        }
    }
}
