import Foundation

/// An exact information limit, deliberately separate from realistic workloads.
/// All alternatives look identical until protected validation. One unknown
/// profile is twice as fast there. Each possible winner has the same prior.
enum Bounds {
    struct Result: Encodable {
        let method: String
        let budget, slots, alternatives, visited, successCount: Int
        let selected: [Int]
        let maximumFraction: Double
    }

    static func evaluate(_ revision: SearchRevision) throws -> [Result] {
        let world = try Landscape(.flat, key: 58199)
        let ids = Array(world.ids.dropFirst())
        var results = [Result]()
        for budget in [16, 64, 128] {
            for slots in 1...3 {
                var plan = world.plan(
                    method: .portfolio, revision: revision, budget: budget, minutes: 0, seed: 7919)
                plan.options.finalists = slots
                plan.options.tuning?.pivotOnPlateau = false
                var run = Campaign(plan: plan, prior: [])
                var clock = Simulator(world)
                while let job = try run.next() {
                    run.rows.append(clock.measure(job, plan: plan))
                }
                run.finished = true
                guard try run.report().winner == nil else {
                    throw AppFailure("Flat case promoted a profile.")
                }
                let selected = run.at(.final).map(\.job.index)
                let visited = run.at(.pilot).map(\.job.index)
                let count = ids.filter { selected.contains($0) }.count
                guard Set(visited).count == budget, count == slots, selected.allSatisfy(visited.contains)
                else {
                    throw AppFailure("Unexpected cohort in the hidden-winner test.")
                }
                // Every unselected world has exactly the same complete trace.
                // Check the remaining worlds with the production decision.
                for id in selected {
                    var probe = run
                    guard
                        let i = run.rows.firstIndex(where: {
                            $0.job.stage == .final && $0.job.index == id
                        })
                    else {
                        throw AppFailure("Missing finalist.")
                    }
                    let job = run.rows[i].job
                    var replay = Simulator(world, hiddenWinner: id)
                    probe.rows[i] = replay.measure(job, plan: plan)
                    guard try probe.report().winner == job.trial else {
                        throw AppFailure("Hidden winner missed.")
                    }
                }
                results.append(
                    .init(
                        method: revision.rawValue, budget: budget, slots: slots, alternatives: ids.count,
                        visited: visited.count, successCount: count, selected: selected,
                        maximumFraction: Double(slots) / Double(ids.count)))
            }
        }
        return results
    }
}
