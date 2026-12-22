import Foundation

/// Sufficient statistics only. No protected outcomes or model text enter search.
struct PilotObservation: Codable, Sendable, Equatable {
    var index, hits: Int
    var seconds, first, peak, rate: Double
    var complete: Bool
    var repeats: Int?
    /// Eight outcomes from the latest compatible complete screen. No answer text.
    var previousHits: UInt8?
    var variance: Double?
    var learnedBy: Strategy?
    var cost: Double?
    var benefit: Double?
    var failures: Int?
    init(_ index: Int, _ row: TrialResult) {
        self.index = index
        hits = row.hits
        seconds = row.total
        first = row.first
        peak = row.peak
        rate = TrialResult.middle(row.speeds)
        complete = !row.samples.contains { $0.deadline == true || $0.outputLimit == true }
    }
    func eligible(_ goals: Experiment) -> Bool {
        complete && peak <= Double(goals.maximumGiB) && ((goals.throughput ?? 0) == 0 || rate > 0)
    }
    func preference(_ p: Experiment) -> Double {
        if !eligible(p) { return -1 }
        let weights = Double(p.quality + p.latency + p.firstText + p.memory + (p.throughput ?? 0))
        let quality = Double(p.quality) * Double(hits) / 8
        let time = Double(p.latency) / (1 + seconds / 16) + Double(p.firstText) / (1 + first)
        let efficiency =
            Double(p.memory) / (1 + peak / 16) + Double(p.throughput ?? 0) * rate / (50 + rate)
        return (quality + time + efficiency) / weights
    }
    func dominates(_ b: Self) -> Bool {
        hits >= b.hits && seconds <= b.seconds && first <= b.first && peak <= b.peak && rate >= b.rate
            && (hits > b.hits || seconds < b.seconds || first < b.first || peak < b.peak
                || rate > b.rate)
    }
    static func frontier(_ rows: [Self]) -> [Self] {
        rows.filter { candidate in !rows.contains { $0.dominates(candidate) } }
    }
}

struct SearchStep: Codable, Equatable, Sendable {
    let index: Int
    let method: StudioMethod
    let reason: String
    var proposal: Bid?
}

struct Portfolio: Sendable {
    let space: ParameterSpace
    let options: StudioOptions
    let goals: Experiment
    let prior: [PilotObservation]
    init(_ options: StudioOptions, goals: Experiment, prior: [PilotObservation]) throws {
        try goals.validate()
        let space = try ParameterSpace(options)
        self.space = space
        guard prior.count <= space.count, Set(prior.map(\.index)).count == prior.count,
            options.useHistory || prior.isEmpty,
            prior.allSatisfy({
                (0..<space.count).contains($0.index) && (0...8).contains($0.hits) && $0.seconds > 0
                    && $0.first > 0 && $0.peak > 0 && $0.rate >= 0
            })
        else {
            throw AppFailure("Invalid experiment history.")
        }
        self.prior = prior
        self.options = options
        self.goals = goals
    }

    func next(_ measured: [PilotObservation]) throws -> SearchStep {
        let used = Set(measured.map(\.index))
        guard used.count == measured.count, used.count < min(space.count, options.budget) else {
            throw AppFailure("Search budget exhausted.")
        }
        let history = prior.filter { !used.contains($0.index) }
        let data = measured + history
        let explored = Set(data.map(\.index))
        let ranked = data.filter { $0.eligible(goals) }.sorted {
            let a = $0.preference(goals)
            let b = $1.preference(goals)
            return a == b ? $0.index < $1.index : a > b
        }
        if measured.isEmpty {
            return SearchStep(index: 0, method: .grid, reason: "Measure the starting configuration.")
        }
        // Re-test the strongest historical point while reserving a place for new coverage.
        if measured.count == 1, options.budget >= 3, options.method != .grid,
            let priorLeader = ranked.first(where: { !used.contains($0.index) })
        {
            return SearchStep(
                index: priorLeader.index, method: .coordinate,
                reason: "Retest the strongest prior under current conditions.")
        }
        let avoid = explored.count < space.count ? explored : used
        if let first = space.segments.first(where: { !avoid.contains($0.start) }) {
            return SearchStep(
                index: first.start, method: .grid,
                reason: "Isolate \(first.backend.label) on the starting model.")
        }
        let round = measured.count
        var rng = StudioRandom(state: options.seed &+ UInt64(round) &* 7919)
        var method = options.method
        if method == .portfolio {
            let cycle: [StudioMethod] = [.coordinate, .bayesian, .evolutionary, .pareto, .grid]
            method = cycle[(round - 1) % cycle.count]
        }
        let free = space.count - avoid.count
        func firstFree() -> Int { (0..<space.count).first { !avoid.contains($0) } ?? 0 }
        if method == .grid || ranked.isEmpty {
            return SearchStep(
                index: firstFree(), method: .grid, reason: "Visit the next uncovered coordinate.")
        }
        let best = ranked[0]
        if method == .coordinate {
            for parent in ranked.prefix(12) {
                if let id = space.neighbors(parent.index).first(where: { !avoid.contains($0) }) {
                    return SearchStep(
                        index: id, method: method, reason: "Vary one setting from #\(parent.index).")
                }
            }
        }
        if method == .evolutionary {
            let pool = Array(ranked.prefix(10))
            for _ in 0..<48 {
                let a = pool[rng.pick(pool.count)].index
                let b = pool[rng.pick(pool.count)].index
                let group = space.segment(a)
                var child = group.point(a)
                guard !child.isEmpty else { continue }
                if group.start == space.segment(b).start {
                    let other = group.point(b)
                    for i in child.indices where rng.pick(2) == 0 { child[i] = other[i] }
                }
                let k = rng.pick(child.count)
                child[k] = (child[k] + 1 + rng.pick(group.sizes[k] - 1)) % group.sizes[k]
                let id = group.index(child)
                if !avoid.contains(id) {
                    return SearchStep(
                        index: id, method: method,
                        reason: "Recombine #\(a) and #\(b), then mutate one axis.")
                }
            }
        }
        var pool = Set(space.neighbors(best.index).filter { !avoid.contains($0) })
        for _ in 0..<512 where pool.count < min(128, free) {
            let id = rng.pick(space.count)
            if !avoid.contains(id) { pool.insert(id) }
        }
        if pool.isEmpty { pool.insert(firstFree()) }
        let choices = pool.sorted()
        if method == .bayesian {
            let train =
                Array(data.suffix(16))
                + Array(measured.suffix(16)).filter { !data.suffix(16).contains($0) }
            let model = KernelPosterior(
                features: train.map { space.features($0.index) },
                targets: train.map { $0.preference(goals) })
            let selected = choices.max {
                model.acquisition(space.features($0)) < model.acquisition(space.features($1))
            }!
            return SearchStep(
                index: selected, method: method,
                reason: "Balance predicted utility with uncertainty from \(train.count) measurements.")
        }
        let frontier = PilotObservation.frontier(Array(ranked.prefix(96)))
        let vectors = frontier.map { space.features($0.index) }
        func separation(_ id: Int) -> Int {
            let point = space.features(id)
            return vectors.map { zip(point, $0).filter { $0 != $1 }.count }.min() ?? 0
        }
        let selected = choices.max { separation($0) < separation($1) }!
        return SearchStep(
            index: selected, method: .pareto,
            reason: "Explore away from \(frontier.count) non-dominated observations.")
    }
}

/// Gaussian process with a categorical Hamming kernel, fixed observation noise
/// and an upper confidence bound. Factorization order and tie breaking are fixed.
private struct KernelPosterior {
    let features: [[Int]]
    let lower: [[Double]]
    let coefficients: [Double]
    static func kernel(_ a: [Int], _ b: [Int]) -> Double {
        zip(a, b).reduce(1.0) { $0 * ($1.0 == $1.1 ? 1 : 0.55) }
    }
    init(features: [[Int]], targets: [Double]) {
        self.features = features
        let n = features.count
        var matrix = Array(repeating: Array(repeating: 0.0, count: n), count: n)
        var y = targets
        for i in 0..<n {
            for j in 0...i {
                var a = Self.kernel(features[i], features[j])
                for k in 0..<j { a -= matrix[i][k] * matrix[j][k] }
                matrix[i][j] = i == j ? sqrt(max(0.000001, a + 0.03)) : a / matrix[j][j]
            }
            for j in 0..<i { y[i] -= matrix[i][j] * y[j] }
            y[i] /= matrix[i][i]
        }
        self.lower = matrix
        self.coefficients = y
    }
    func acquisition(_ point: [Int]) -> Double {
        var x = features.map { Self.kernel($0, point) }
        for i in x.indices {
            for j in 0..<i { x[i] -= lower[i][j] * x[j] }
            x[i] /= lower[i][i]
        }
        let mean = zip(x, coefficients).reduce(0.0) { $0 + $1.0 * $1.1 }
        let variance = max(0, 1 - x.reduce(0.0) { $0 + $1 * $1 })
        return ((mean + 0.45 * sqrt(variance)) * 1e9).rounded()
    }
}
