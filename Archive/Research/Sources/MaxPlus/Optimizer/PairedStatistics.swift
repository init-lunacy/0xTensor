import Foundation

/// The order is part of the evidence format. The second pass starts at item 3.
/// Validation pairs observations by applying the inverse rotation.
enum ProbeOrder {
    static let stride = 3
    static func index(_ position: Int, pass: Int, count: Int) -> Int {
        (position + pass * stride) % count
    }
    static func secondPassOffset(for index: Int, count: Int) -> Int {
        count + (index + count - stride) % count
    }
}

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
        median = (sorted[(n - 1) / 2] + sorted[n / 2]) / 2
        upper = sorted[n - k - 1]
        nominal = 1 - 2 * tail
    }
}

enum PairedStatistics {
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
}
