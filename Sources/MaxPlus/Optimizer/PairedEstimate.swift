import Foundation

/// One independent unit is a question, including both orders. The sign
/// interval needs independent draws with a common median. A designed bank
/// and shared device load make it a sensitivity diagnostic, not a guarantee.
struct MedianBand: Codable, Sendable {
    let lower, median, upper, nominal: Double
    init(_ values: [Double]) {
        let sorted = values.sorted()
        let n = sorted.count
        precondition((8...20).contains(n))
        var mass = pow(0.5, Double(n))
        var tail = 0.0
        var trim = 0
        while trim < n / 2 && tail + mass <= 0.05 {
            tail += mass
            trim += 1
            mass *= Double(n - trim + 1) / Double(trim)
        }
        // trim is the number of terms in P(Bin(n, 0.5) <= k).
        let k = trim - 1
        lower = sorted[k]
        median = TrialResult.middle(sorted)
        upper = sorted[n - k - 1]
        nominal = 1 - 2 * tail
    }
}

struct PairedEstimate: Codable, Sendable {
    let questions: Int
    let utility, timePercent: MedianBand
    let losses, gains, changed: Int
    let lossRiskUpper: Double
    let orderEffects: [Double]
    let accuracyDeltas: [Int]
    let aggregateDeltas: [Double]

    /// Exact one-sided 95% binomial upper bound for any loss on a question.
    /// Even a perfect eight-item run leaves considerable uncertainty.
    static func upperRisk(_ k: Int, of n: Int) -> Double {
        guard k < n else { return 1 }
        var lo = 0.0
        var hi = 1.0
        for _ in 0..<48 {
            let p = (hi + lo) / 2
            var term = pow(1 - p, Double(n))
            var cumulative = term
            for i in 0..<k {
                term *= Double(n - i) / Double(i + 1) * p / (1 - p)
                cumulative += term
            }
            if cumulative > 0.05 { lo = p } else { hi = p }
        }
        return hi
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
