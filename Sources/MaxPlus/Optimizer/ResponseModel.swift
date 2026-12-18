import Foundation

/// Learn relative sensitivity from matched changes. Train separate posteriors
/// for measured utility and correctness, retaining repeat variance per point.
struct ResponseModel {
    struct Estimate { let utility, accuracy, uncertainty: Double }
    private let points: [[Int]]
    private let factors: [Double]
    private let lower: [[Double]]
    private let benefit, quality: [Double]
    let sensitivity: [Double]
    private let mixes: [ProjectionMix]

    init(space: ParameterSpace, history: [PilotObservation], goals: Experiment) {
        mixes = space.mixes
        let data = Array(history.prefix(36))
        let vectors = data.map { space.features($0.index) }
        let scores = data.map { max(0, $0.preference(goals)) }
        let hits = data.map { Double($0.hits) / 8 }
        var sums = Array(repeating: 0.0, count: StudioAxis.allCases.count + 1)
        var counts = sums
        for i in vectors.indices {
            for j in 0..<i {
                var key: Int?
                for k in vectors[i].indices where vectors[i][k] != vectors[j][k] {
                    if key != nil {
                        key = nil
                        break
                    }
                    key = k
                }
                if let key {
                    sums[key] += abs(scores[i] - scores[j])
                    counts[key] += 1
                }
            }
        }
        let sens = sums.indices.map { (sums[$0] + 0.12) / (counts[$0] + 2) }
        let scales = sens.map { max(0.22, min(0.93, 1 - 3.5 * $0)) }
        points = vectors
        factors = scales
        sensitivity = sens
        var matrix = Array(repeating: Array(repeating: 0.0, count: data.count), count: data.count)
        var u = scores.map { $0 - 0.5 }
        var q = hits.map { $0 - 0.5 }
        // Solve Lw = y using the same Cholesky factor for both outputs.
        for i in data.indices {
            for j in 0...i {
                var value = Self.kernel(vectors[i], vectors[j], scales, space.mixes)
                for k in 0..<j { value -= matrix[i][k] * matrix[j][k] }
                let noise = (0.025 + (data[i].variance ?? 0)) / Double(data[i].repeats ?? 1)
                matrix[i][j] = i == j ? sqrt(max(1e-7, value + noise)) : value / matrix[j][j]
            }
            for j in 0..<i {
                u[i] -= matrix[i][j] * u[j]
                q[i] -= matrix[i][j] * q[j]
            }
            u[i] /= matrix[i][i]
            q[i] /= matrix[i][i]
        }
        lower = matrix
        benefit = u
        quality = q
    }
    private static func kernel(_ x: [Int], _ y: [Int], _ scale: [Double], _ mixes: [ProjectionMix])
        -> Double
    {
        var k = 1.0
        for i in x.indices where x[i] != y[i] {
            guard i > 0, x[i] >= 0, y[i] >= 0 else {
                k *= scale[i]
                continue
            }
            let axis = StudioAxis.allCases[i - 1]
            switch axis {
            case .threads, .batch:
                let a = Double(axis.choices[x[i]]) ?? 1
                let b = Double(axis.choices[y[i]]) ?? 1
                k *= pow(scale[i], abs(log2(a / b)))
            case .selector:
                let levels = [0, -2, 2, -1, 1]
                k *= pow(scale[i], Double(abs(levels[x[i]] - levels[y[i]])) / 2)
            case .weights where x[i] > 0 && y[i] > 0:
                let a = mixes[x[i] - 1]
                let b = mixes[y[i] - 1]
                let fraction = abs(
                    Double(a.high) / Double(a.family.size) - Double(b.high) / Double(b.family.size))
                let distance =
                    (a.family == b.family ? 0.0 : 1.0) + fraction + Double(abs(a.strength - b.strength))
                    / 25
                k *= scale[i] + (1 - scale[i]) * exp(-distance)
            default: k *= scale[i]
            }
        }
        return k
    }
    func predict(_ point: [Int]) -> Estimate {
        var v = points.map { Self.kernel($0, point, factors, mixes) }
        var mean = 0.5
        var hits = 0.5
        var variance = 1.0
        for i in points.indices {
            for j in 0..<i { v[i] -= lower[i][j] * v[j] }
            v[i] /= lower[i][i]
            mean += v[i] * benefit[i]
            hits += v[i] * quality[i]
            variance -= v[i] * v[i]
        }
        return Estimate(
            utility: min(1, max(0, mean)), accuracy: min(1, max(0, hits)),
            uncertainty: sqrt(max(0, variance)))
    }
}
