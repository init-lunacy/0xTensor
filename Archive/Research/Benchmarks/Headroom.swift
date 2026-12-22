import Foundation

/// Offline discovery diagnostic. No application plan is promoted or persisted.
/// Beyond 128 only ask for proposals and measure a hindsight upper bound.
@main enum Headroom {
    struct Point: Encodable {
        let instance: Int
        let terrain: String
        let pilots: Int
        let optimum, found, seconds: Double
    }
    static func main() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let cases: [Terrain] = [.additive, .memory, .mirage, .saddle]
        while let line = readLine() {
            let previous = try JSONDecoder().decode(Outcome.self, from: Data(line.utf8))
            let expanded = previous.method == "3.3"
            guard previous.method == "3.2" || expanded else { continue }
            let revision: SearchRevision = expanded ? .observed : .adaptive
            guard let family = Terrain(rawValue: previous.terrain), let i = cases.firstIndex(of: family),
                previous.ceilingCount == (expanded ? 591360 : 143360), previous.pilots <= 128
            else { throw AppFailure("Wrong space.") }
            let index = previous.instance
            let key = Landscape.hash(
                (expanded ? 21_602_393 : 98_292_631) &+ UInt64(index) * 2099 &+ UInt64(i) * 287)
            let world = try Landscape(family, key: key, expanse: !expanded, expanded: expanded)
            guard world.optimum == previous.optimum else { throw AppFailure("World mismatch.") }
            let plan = world.plan(
                method: .portfolio, revision: revision, budget: 128, minutes: 0,
                seed: UInt64(4181 * index + 42))
            let domain = try Domain(plan.options)
            var clock = Simulator(world)
            var rows = [StudioRow]()
            var seen = Set<Int>()
            var best = 0.0
            let checkpoints =
                expanded ? [64, 128, 192, 256, 384, 512, 768, 1024] : [64, 128, 192, 256, 384, 512]
            let limits =
                expanded && CommandLine.arguments.contains("--extend")
                ? checkpoints + [1536, 2048] : checkpoints
            for n in 0..<limits.last! {
                let round = SearchRound(domain: domain, goals: plan.goals, rows: rows, prior: [])
                let step = try revision.plan(round, gaps: [])
                guard domain.admits(step.index), seen.insert(step.index).inserted,
                    n >= previous.order.count || previous.order[n] == step.index
                else { throw AppFailure("Invalid search extension.") }
                let job = JobSpec(
                    stage: .pilot, index: step.index, trial: try domain.space.trial(step.index),
                    proposal: step, screen: plan.design?.pilots)
                rows.append(clock.measure(job, plan: plan))
                best = max(best, world.table[step.index]!.gain(over: world.table[0]!))
                if n + 1 == previous.pilots && best != previous.found {
                    throw AppFailure("Prefix drift.")
                }
                if limits.contains(n + 1) {
                    let point = Point(
                        instance: index, terrain: family.rawValue, pilots: n + 1, optimum: world.optimum,
                        found: best, seconds: clock.total)
                    FileHandle.standardOutput.write(try encoder.encode(point) + Data([10]))
                }
            }
        }
    }
}
