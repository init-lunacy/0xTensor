import Foundation

/// Kernel ridge regression with a separate discount on interactions.
/// Each setting has a shared main effect across configurations. Sparse
/// measurements shrink towards the empirical mean rather than an arbitrary score.
struct FactorModel {
    struct Prediction {
        let quality, gain, unexplained: Double
    }
    let x: [[Int]]
    let l: [[Double]]
    let baseQuality, baseScore: Double
    let hits, utility: [Double]
    let varying: [Int]
    let interaction: Double

    // Share information by projection family, high-precision fraction and strength.
    // Recipe IDs have no ordinal meaning.
    private static let recipeAxis = StudioAxis.allCases.firstIndex(of: .weights)! + 1
    private let similarities: [[Double]]
    private static let stock = matrix(StudioAxis.mixes)
    private static func matrix(_ mixes: [ProjectionMix]) -> [[Double]] {
        mixes.map { a in
            mixes.map { b in
                let d = Double(a.high) / Double(a.family.size) - Double(b.high) / Double(b.family.size)
                let u = Double(a.strength - b.strength) / 25
                return (a.family == b.family ? 0.56 : 0.0) + 0.18 * exp(-d * d * 5) + 0.26 * exp(-u * u)
            }
        }
    }
    let sharing: Double
    // One-hot main effects and independent coefficients on pairs of features.
    private static func dot(
        _ a: [Int], _ b: [Int], _ dims: [Int], _ interaction: Double, _ sharing: Double,
        _ similarities: [[Double]]
    ) -> Double {
        var same = 0.0
        for i in dims where a[i] == b[i] { same += 1 }
        if sharing > 0 {
            let x = a[recipeAxis]
            let y = b[recipeAxis]
            if x > 0 && y > 0 { same += sharing * similarities[x - 1][y - 1] }
        }
        return 0.25 + same + interaction * same * (same - 1) / 2
    }
    init(
        _ data: [PilotObservation], space: ParameterSpace, goals: Experiment, interaction: Double,
        sharing: Double = 0
    ) {
        similarities =
            space.mixes.count == StudioAxis.mixes.count ? Self.stock : Self.matrix(space.mixes)
        self.sharing = sharing
        self.interaction = interaction
        let dims =
            (space.segments.count > 1 ? [0] : [])
            + StudioAxis.allCases.enumerated().compactMap { i, axis in
                space.segments.contains { $0.axes.contains(axis) } ? i + 1 : nil
            }
        varying = dims
        let vectors = data.map { space.features($0.index) }
        x = vectors
        let n = data.count
        var a = Array(repeating: Array(repeating: 0.0, count: n), count: n)
        let scores = data.map { max(0, $0.preference(goals)) }
        let q = data.map { Double($0.hits) / 8 }
        let m = Double(max(1, n))
        let center = scores.reduce(0, +) / m
        let quality = q.reduce(0, +) / m
        baseQuality = quality
        baseScore = center
        var u = scores.map { $0 - center }
        var v = q.map { $0 - quality }
        for i in data.indices {
            for j in 0...i {
                var t = Self.dot(vectors[i], vectors[j], dims, interaction, sharing, similarities)
                for k in 0..<j { t -= a[i][k] * a[j][k] }
                let noise =
                    0.12 + min(2, 25 * (data[i].variance ?? 0)) + 0.18
                    / Double(max(1, data[i].repeats ?? 1))
                a[i][j] = i == j ? sqrt(max(1e-8, t + noise)) : t / a[j][j]
            }
            for j in 0..<i {
                u[i] -= a[i][j] * u[j]
                v[i] -= a[i][j] * v[j]
            }
            u[i] /= a[i][i]
            v[i] /= a[i][i]
        }
        l = a
        hits = v
        utility = u
    }
    func predict(_ point: [Int]) -> Prediction {
        let scale = Self.dot(point, point, varying, interaction, sharing, similarities)
        var residual = scale
        var u = baseScore
        var q = baseQuality
        var value = [Double]()
        value.reserveCapacity(x.count)
        for i in x.indices {
            var k = Self.dot(point, x[i], varying, interaction, sharing, similarities)
            for j in 0..<i { k -= value[j] * l[i][j] }
            k /= l[i][i]
            residual -= k * k
            q += hits[i] * k
            u += utility[i] * k
            value.append(k)
        }
        return .init(
            quality: max(0, min(1, q)), gain: max(0, min(1, u)),
            unexplained: sqrt(max(0, residual / scale)))
    }
}
