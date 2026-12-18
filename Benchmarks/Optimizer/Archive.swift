import Foundation

/// Replay only measured pilot cells in the old 9 x 2 x 2 grid. No completion
/// or setup cost is imputed for a missing trial. We only score pilot ranking.
enum Archive {
    struct Source: Decodable {
        struct Record: Decodable { let pilots: [TrialResult] }
        let automatic: Record
    }
    struct Result: Encodable {
        let weight, method: String
        let order: [Int]
        let utility: [Double]
        let optimum: Double
        let matchAfterTwo, matchAfterThree: Bool
    }
    static func replay(_ input: Data, revision: SearchRevision) throws -> [Result] {
        let source = try JSONDecoder().decode(Source.self, from: input)
        let panels = Dictionary(
            grouping: source.automatic.pilots.filter {
                $0.trial.profile.routing == .apex && $0.trial.effort == .auto
            }, by: { $0.trial.profile.weights })
        var results = [Result]()
        for w in Weights.allCases {
            guard let rows = panels[w], rows.count == 4 else {
                throw AppFailure("Incomplete historical grid.")
            }
            var o = StudioOptions.adaptive
            o.source = .installed(w)
            o.axes = [.cache]
            o.budget = 4
            o.finalists = 1
            o.protectedRun = false
            var g = Experiment()
            g.minimumAccuracy = 0
            let space = try Domain(o)
            var mapping = [Int: TrialResult]()
            for row in rows {
                let p = row.trial.profile
                let id = (p.runtime == .stock ? 2 : 0) + (p.compactKV ? 1 : 0)
                guard mapping[id] == nil,
                    row.samples.map(\.prompt) == Array(AdaptiveScreen.ids.prefix(8))
                else { throw AppFailure("Wrong historical samples.") }
                mapping[id] = TrialResult(trial: try space.space.trial(id), samples: row.samples)
            }
            let values = (0..<4).map { PilotObservation($0, mapping[$0]!).preference(g) }
            let maximum = values.max()!
            var modes = ["3.0", revision.rawValue]
            if let next = SearchRevision(rawValue: "3.2") { modes.append(next.rawValue) }
            for mode in modes {
                o.planner = SearchRevision(rawValue: mode)
                let replayDomain = try Domain(o)
                var observed = [StudioRow]()
                for _ in 0..<4 {
                    let r = SearchRound(domain: replayDomain, goals: g, rows: observed, prior: [])
                    let step = try o.planner.map { try $0.plan(r, gaps: []) } ?? r.proposal()
                    guard !observed.contains(where: { $0.job.index == step.index }),
                        let result = mapping[step.index]
                    else { throw AppFailure("Illegal archive proposal.") }
                    observed.append(
                        .init(
                            job: .init(
                                stage: .pilot, index: step.index, trial: result.trial, proposal: step),
                            result: result, setupSeconds: 0, thermal: "nominal", power: "Unknown",
                            lowPower: false))
                }
                let order = observed.map(\.job.index)
                results.append(
                    .init(
                        weight: w.rawValue, method: mode, order: order, utility: values,
                        optimum: maximum,
                        matchAfterTwo: order.prefix(2).contains { values[$0] == maximum },
                        matchAfterThree: order.prefix(3).contains { values[$0] == maximum }))
            }
        }
        return results
    }
}
