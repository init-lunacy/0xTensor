import Foundation

/// Isolate survivor selection. Reuse only the pilot order, regenerate the
/// measurements, and ask the normal scheduler to make each independent cut.
@main enum Pressure {
    struct Result: Encodable {
        let instance: Int
        let terrain: String
        let optimum: Double
        let pilots: Int
        let finalists: Int
        let found, cut, check, retained, seconds: Double
    }
    static func main() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        guard args.isEmpty || args == ["--full"] || args == ["--signals"] else {
            throw AppFailure("Expected --signals or --full.")
        }
        let full = args == ["--full"]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let decoder = JSONDecoder()
        while let line = readLine() {
            let row = try decoder.decode(Outcome.self, from: Data(line.utf8))
            guard row.method == "3.1" else { continue }
            guard let kind = Terrain(rawValue: row.terrain),
                let index = Terrain.allCases.firstIndex(of: kind)
            else { throw AppFailure("Unknown problem.") }
            let salt: UInt64 = index < 8 ? 81_299_473 : (index < 12 ? 738713 : 76_355_289)
            let ordinal = index < 8 ? index : (index - 8) % 4
            let key = Landscape.hash(salt &+ UInt64(row.instance) * 2099 &+ UInt64(ordinal) * 287)
            let world = try Landscape(kind, key: key)
            guard world.optimum == row.optimum, world.ids.count == row.ceilingCount,
                row.persisted == 0, row.order.count == row.pilots
            else {
                throw AppFailure("Requires cold standard, stress or conflict traces.")
            }
            var plan = world.plan(
                method: .portfolio, revision: .efficient, budget: row.pilots, minutes: 0,
                seed: UInt64(4181 * row.instance + 42))
            var sim = Simulator(world)
            let start = JobSpec(stage: .opening, index: -1, trial: AutoSelection.baseline)
            var prefix = [sim.measure(start, plan: plan)]
            for id in row.order {
                let job = JobSpec(stage: .pilot, index: id, trial: try world.domain.space.trial(id))
                prefix.append(sim.measure(job, plan: plan))
            }
            if args == ["--signals"] {
                let probe = StopProbe(
                    Campaign(plan: plan, prior: [], rows: prefix), space: world.domain.space,
                    instance: row.instance, terrain: row.terrain)
                FileHandle.standardOutput.write(try encoder.encode(probe) + Data([10]))
                continue
            }
            // In --full mode replay the scheduler from scratch and check that
            // disabling early termination preserves the original search prefix.
            if full {
                plan.options.budget = 128
                prefix = []
                sim = Simulator(world)
            }
            plan.options.tuning?.pivotOnPlateau = false
            for slots in (full ? 2...2 : 1...3) {
                plan.options.finalists = slots
                var run = Campaign(plan: plan, prior: [], rows: prefix)
                var clock = sim
                while let job = try run.next() {
                    guard full || job.stage != .pilot else { throw AppFailure("Extra pilot requested.") }
                    run.rows.append(clock.measure(job, plan: plan))
                }
                func best(_ stage: Stage) -> Double {
                    run.at(stage).map { world.table[$0.job.index]!.gain(over: world.table[0]!) }.max()
                        ?? 0
                }
                let result = Result(
                    instance: row.instance, terrain: row.terrain, optimum: world.optimum,
                    pilots: run.at(.pilot).count, finalists: slots, found: best(.pilot), cut: best(.cut),
                    check: best(.check), retained: best(.final), seconds: clock.total)
                if full {
                    guard run.at(.pilot).map(\.job.index).starts(with: row.order),
                        result.pilots == min(128, world.ids.count)
                    else { throw AppFailure("Divergent full search.") }
                } else {
                    guard abs(result.found - row.found) < 1e-7,
                        slots != 2
                            || (abs(result.retained - row.selected) < 1e-7
                                && abs(clock.total - row.seconds) < 1e-6)
                    else { throw AppFailure("Replay drift.") }
                }
                FileHandle.standardOutput.write(try encoder.encode(result) + Data([10]))
            }
        }
    }
}
