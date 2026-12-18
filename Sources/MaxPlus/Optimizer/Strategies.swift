import Foundation

enum Strategy: String, CaseIterable, Codable, Sendable {
    case anchor = "Reference"
    case diagnostic = "Diagnosis"
    case design = "Coverage"
    case coordinate = "Coordinate"
    case bayes = "Bayesian"
    case evolution = "Evolution"
    case pareto = "Pareto"
    case grid = "Grid"
    case retest = "Retest"
    var method: StudioMethod {
        switch self {
        case .anchor, .grid: .grid
        case .bayes: .bayesian
        case .evolution: .evolutionary
        case .pareto: .pareto
        case .coordinate, .retest: .coordinate
        default: .portfolio
        }
    }
}

struct Bid: Codable, Equatable, Sendable {
    let strategy: Strategy
    let parent: Int
    let pivot: Bottleneck?
    let changed: [StudioAxis]
    let costClass: InterventionCost
    let predictedSeconds: Int
    let expectedPoints, uncertainty, priority: Int
}
struct StrategyScore: Codable, Sendable {
    let strategy: Strategy
    let attempts, improvements: Int
    let seconds, gain: Double
    init(_ strategy: Strategy, _ observations: [PilotObservation]) {
        self.strategy = strategy
        let group = observations.filter { $0.learnedBy == strategy }
        attempts = group.count
        improvements = group.filter { ($0.benefit ?? 0) > 0 }.count
        seconds = group.reduce(0) { $0 + ($1.cost ?? 0) }
        gain = group.reduce(0) { $0 + ($1.benefit ?? 0) }
    }
    func weight(_ total: Int) -> Double {
        let exploration = sqrt(log(Double(total + 2)) / Double(attempts + 1))
        let returnRate = min(1, gain * 240 / max(1, seconds))
        return 0.72 + returnRate + 0.24 * exploration + 0.25 * Double(improvements)
            / Double(attempts + 1)
    }
}

/// Independent proposals share a deterministic candidate set and predicted costs.
/// A strategy never sees the final questions, validation outcomes or a launcher.
struct Opportunity {
    let index: Int
    let axes: [StudioAxis]
    let backendChange: Bool
    let kind: InterventionCost
    let seconds: Double
    let estimate: ResponseModel.Estimate
    let diversity: Double
    let sensitivity: Double
    let untestedValues: Int
    let predictedGain: Double
    let genes: Bool
    let diagnosis: Double
}
struct StrategyRule {
    let strategy: Strategy
    let score: (Opportunity) -> Double?
    static var registry: [Self] {
        [
            .init(strategy: .diagnostic) { x in
                x.diagnosis > 0 ? 1.2 + x.diagnosis : nil
            },
            .init(strategy: .coordinate) { x in
                x.axes.count + (x.backendChange ? 1 : 0) == 1
                    ? 0.7 + x.sensitivity * 3 + x.predictedGain : nil
            },
            .init(strategy: .bayes) { x in
                0.5 + 3 * x.predictedGain + 0.66 * x.estimate.uncertainty
            },
            .init(strategy: .design) { x in
                x.untestedValues > 0
                    ? 0.48 + 0.21 * Double(min(x.untestedValues, 4)) + x.diversity * 0.32 : nil
            },
            .init(strategy: .evolution) { x in
                x.genes ? 0.81 + x.predictedGain + x.diversity * 0.35 : nil
            },
            .init(strategy: .pareto) { x in 0.46 + 0.52 * x.diversity + x.predictedGain },
        ]
    }
}

extension Domain {
    func offspring(_ parents: [Int], rng: inout StudioRandom) -> Set<Int> {
        guard !parents.isEmpty else { return [] }
        var results = Set<Int>()
        for _ in 0..<32 {
            let a = parents[rng.pick(parents.count)]
            let segment = space.segment(a)
            let peers = parents.filter { space.segment($0).start == segment.start }
            var values = segment.point(a)
            guard !values.isEmpty else { continue }
            let b = segment.point(peers[rng.pick(peers.count)])
            for i in values.indices where rng.pick(2) == 0 { values[i] = b[i] }
            let i = rng.pick(values.count)
            values[i] = (values[i] + 1 + rng.pick(segment.sizes[i] - 1)) % segment.sizes[i]
            results.insert(segment.index(values))
        }
        return results
    }
}

struct SearchCost {
    let setup, warm, build, wait: Double
    let resident: Profile?
    let targets: Set<ProjectionMix>
    let selectors: Set<Int>
    init(_ rows: [StudioRow]) {
        let phases = rows.compactMap(\.execution)
        func estimate(_ values: [Double], _ fallback: Double) -> Double {
            let measured = values.filter { $0 > 0.01 }
            return measured.isEmpty ? fallback : TrialResult.middle(measured)
        }
        setup = estimate(phases.filter { !$0.reused }.map(\.activation), 25)
        warm = estimate(phases.map(\.warmup), 1)
        build = estimate(phases.map(\.build), 90)
        wait = estimate(rows.map(\.result.total), 40)
        resident = rows.last?.job.trial.profile.resident
        targets = Set(rows.compactMap { $0.job.trial.profile.discovery?.target })
        selectors = Set(rows.compactMap { $0.job.trial.profile.discovery?.selector })
    }
    func estimate(_ profile: Profile) -> (InterventionCost, Double) {
        if let r = profile.discovery,
            (r.target.map { !targets.contains($0) } ?? false)
                || (r.selector != 0 && !selectors.contains(r.selector))
        {
            return (.build, build + setup + warm + wait)
        }
        if profile.resident == resident { return (.request, warm + wait) }
        return (.restart, setup + warm + wait)
    }
}
