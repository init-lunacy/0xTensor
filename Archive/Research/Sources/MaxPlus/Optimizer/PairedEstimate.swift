import Foundation

struct PairedEstimate: Codable, Sendable {
    let questions: Int
    let utility, timePercent: MedianBand
    let losses, gains, changed: Int
    let lossRiskUpper: Double
    let orderEffects: [Double]
    let accuracyDeltas: [Int]
    let aggregateDeltas: [Double]

    static func upperRisk(_ k: Int, of n: Int) -> Double {
        PairedStatistics.upperRisk(k, of: n)
    }

    /// Positive utility favors B. Negative latency favors B. No pairing by
    /// array position across orders, since the second order rotates prompts.
    init?(orders: [(TrialResult, TrialResult)], goals: Experiment) {
        guard let first = orders.first, (1...2).contains(orders.count) else { return nil }
        let keys = first.0.samples.map(\.prompt)
        guard (8...20).contains(keys.count), Set(keys).count == keys.count else { return nil }
        let weight = Double(
            goals.quality + goals.latency + goals.firstText + goals.memory + (goals.throughput ?? 0))
        guard weight > 0 else { return nil }
        func value(_ row: TrialResult) -> Double { 100 * AutoSelection.utility(row, goals) / weight }
        var effects = [String: [Double]]()
        var times = [String: [Double]]()
        var aHits = [String: [Bool]]()
        var bHits = [String: [Bool]]()
        var lost = Set<String>()
        var won = Set<String>()
        var medians = [Double]()
        var quality = [Int]()
        var totals = [Double]()
        for (a, b) in orders {
            let sequence = a.samples.map(\.prompt)
            guard a.trial == first.0.trial, b.trial == first.1.trial,
                sequence == b.samples.map(\.prompt), sequence.count == keys.count,
                Set(sequence) == Set(keys),
                (a.samples + b.samples).allSatisfy({ s in
                    s.deadline != true && s.outputLimit != true && s.emptyAnswer != true
                        && s.seconds.isFinite && s.seconds > 0 && s.firstText > 0 && s.peakGiB > 0
                        && s.peakGiB <= Double(goals.maximumGiB)
                        && ((goals.throughput ?? 0) == 0 || (s.decodeRate ?? 0) > 0)
                })
            else { return nil }
            var pass = [Double]()
            for (x, y) in zip(a.samples, b.samples) {
                let key = x.prompt
                let delta =
                    value(.init(trial: b.trial, samples: [y]))
                    - value(.init(trial: a.trial, samples: [x]))
                pass.append(delta)
                effects[key, default: []].append(delta)
                times[key, default: []].append(log(y.seconds) - log(x.seconds))
                aHits[key, default: []].append(x.correct)
                bHits[key, default: []].append(y.correct)
                if x.correct && !y.correct { lost.insert(key) }
                if !x.correct && y.correct { won.insert(key) }
            }
            quality.append(b.hits - a.hits)
            totals.append(value(b) - value(a))
            medians.append(TrialResult.middle(pass))
        }
        questions = keys.count
        losses = lost.count
        gains = won.count
        changed =
            keys.filter { key in
                aHits[key]?.first != aHits[key]?.last || bHits[key]?.first != bHits[key]?.last
            }.count
        lossRiskUpper = Self.upperRisk(losses, of: questions)
        orderEffects = medians
        accuracyDeltas = quality
        aggregateDeltas = totals
        utility = MedianBand(keys.map { TrialResult.middle(effects[$0]!) })
        timePercent = MedianBand(keys.map { 100 * expm1(TrialResult.middle(times[$0]!)) })
    }

    var consistentGain: Bool {
        orderEffects.count == 2 && utility.lower > 0 && losses == 0 && orderEffects.allSatisfy { $0 > 0 }
            && aggregateDeltas.allSatisfy { $0 > 0 }
    }
}
