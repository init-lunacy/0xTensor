import Foundation

struct Simulator {
    let world: Landscape
    var resident: Profile?
    var artifacts = Set<ProjectionMix>()
    var selectors = Set<Int>()
    var total = 0.0
    var restarts = 0
    var builds = 0
    let salt: UInt64
    let hiddenWinner: Int?
    init(_ world: Landscape, salt: UInt64 = 0, hiddenWinner: Int? = nil) {
        self.hiddenWinner = hiddenWinner
        self.world = world
        self.salt = salt
    }

    mutating func measure(_ job: JobSpec, plan: CampaignPlan) -> StudioRow {
        let id = max(0, job.index)
        let cell = world.table[id]!
        let profile = job.trial.profile
        var edit = 0.0
        if let recipe = profile.discovery {
            if let mix = recipe.target, artifacts.insert(mix).inserted {
                edit += world.build
                builds += 1
            }
            if recipe.selector != 0 && selectors.insert(recipe.selector).inserted {
                edit += world.build / 4
                builds += 1
            }
        }
        let hot = resident == profile.resident
        if !hot { restarts += 1 }
        resident = profile.resident
        let activation = hot ? 0.0 : world.cold
        let stage = job.stage
        var samples = [TrialSample]()
        let seed = world.key &+ salt &+ ((job.block ?? 0) >= 2 ? 0x89ffa1 : 0)
        for pass in 0..<stage.passes {
            for position in stage.range {
                let second = (job.block ?? 0) >= 2
                let i =
                    second ? stage.range.upperBound - 1 - position + stage.range.lowerBound : position
                let k = ProbeOrder.index(i, pass: pass, count: plan.finalIDs.count)
                let prompt =
                    stage.full
                    ? plan.finalIDs[k]
                    : job.screen?[position - stage.range.lowerBound] ?? AdaptiveScreen.ids[i]
                let shared = Landscape.unit(seed &+ UInt64(i) * 65537)
                let jitter = Landscape.unit(seed &+ UInt64(id) * 7141 &+ UInt64(i) * 1313 &+ 1919) - 0.5
                let offset = stage == .pilot ? cell.bias : 0
                let limit = Double(cell.hits) / 106 + offset + jitter * cell.error
                let easy = world.kind == .ceiling && stage == .pilot
                let correct = stage.full ? cell.correct(k, pass: pass) : (easy || shared < limit)
                let error = stage.full ? 0 : jitter * cell.error * 2 - offset
                var seconds = cell.seconds * max(0.2, 1 + error)
                if stage == .final && id == hiddenWinner { seconds *= 0.5 }
                if !stage.full && world.transfer {
                    let difficulty = 0.5 + Landscape.unit(seed &+ UInt64(i) * 4373)
                    seconds *= difficulty * (stage == .pilot ? 0.85 : 1.24)
                    if world.kind == .burst && jitter > 0.44 { seconds *= 3 }
                }
                var trace = RequestTrace(
                    policy: profile.routing.rawValue, concise: profile.deployment?.concise == true,
                    effort: job.trial.effort == .auto ? "high" : job.trial.effort.rawValue)
                trace.allowance = profile.deployment?.allowance
                trace.calls = cell.retries ? 2 : 0
                trace.engineSeconds = seconds * 0.91
                trace.guided = [Routing.repair, .finite].contains(profile.routing)
                samples.append(
                    .init(
                        prompt: prompt, pass: pass, correct: correct, seconds: seconds,
                        firstText: 0.3 * seconds, peakGiB: cell.peak, decodeRate: 80, thermal: "nominal",
                        toolRetries: trace.calls, trace: profile.deployment == nil ? nil : trace))
            }
        }
        let row = StudioRow(
            job: job, result: .init(trial: job.trial, samples: samples),
            setupSeconds: edit + activation + 0.5,
            thermal: "nominal", power: "AC", lowPower: false,
            execution: .init(build: edit, activation: activation, warmup: 0.5, reused: hot))
        total += row.cost
        return row
    }
}
struct Outcome: Codable {
    let method, terrain: String
    let instance, ceilingCount, pilots: Int
    let optimum, found, selected, atTime, waste, seconds: Double
    let firstGain, firstOptimum: Double?
    let stopsEarly: Bool
    let restarts, builds: Int
    let pivotCorrect: Bool?
    let persisted: Int
    let selectedID: Int
    let order: [Int]
    let methodUse: [String]
    var comparison: ControlledResult?
}
struct Tournament {
    let world: Landscape
    let instance: Int
    let budget: Int
    let minutes: Int
    let seed: UInt64
    let finalists: Int
    let audit: Bool
    var research: ResearchProposal?

    func run(_ name: String) throws -> Outcome {
        let method: StudioMethod
        switch name {
        case "grid": method = .grid
        case "bayes": method = .bayesian
        case "coordinate": method = .coordinate
        case "random", "3.0": method = .portfolio
        default:
            guard SearchRevision(rawValue: name) != nil else { throw AppFailure("Unknown strategy") }
            method = .portfolio
        }
        let random = name == "random"
        var p = world.plan(
            method: method, revision: SearchRevision(rawValue: name), budget: budget, minutes: minutes,
            seed: seed)
        p.options.finalists = finalists
        p.options.research = research
        let previous = try world.repeatRun ? sharedHistory(p) : []
        var trial = Campaign(plan: p, prior: previous)
        var sim = Simulator(world)
        var rng = StudioRandom(state: seed)
        var randomIDs = Array(world.ids.dropFirst()).shuffled(using: &rng)
        let base = world.table[0]!
        var first: Double?
        var optimal: Double?
        var best = 0.0
        var atTime = 0.0
        var waste = 0.0
        var attempts = [Int]()
        var methods = [String]()
        // Search never sees the true utility, test labels or benchmark family.
        while true {
            let job: JobSpec
            if random, !trial.rows.isEmpty, try Orchestrator(trial).stop == .exploring {
                let id = attempts.isEmpty ? 0 : randomIDs.removeLast()
                job = JobSpec(stage: .pilot, index: id, trial: try world.domain.space.trial(id))
            } else if let next = try trial.next() {
                job = next
            } else {
                break
            }
            let row = sim.measure(job, plan: p)
            trial.rows.append(row)
            if job.stage == .pilot {
                attempts.append(job.index)
                methods.append(job.proposal?.proposal?.strategy.rawValue ?? "Random")
                let gain = world.table[job.index]!.gain(over: base)
                if gain > 1e-7 && first == nil { first = sim.total }
                if gain + 1e-7 >= world.optimum && optimal == nil { optimal = sim.total }
                if gain <= best + 1e-7 { waste += row.cost }
                best = max(best, gain)
                if sim.total <= 1200 { atTime = best }
            }
        }
        trial.finished = true
        let plateau = try Orchestrator(trial).stop == .plateau
        let finals = trial.at(.final)
        let id =
            finals.map(\.job.index).max {
                world.table[$0]!.gain(over: base) < world.table[$1]!.gain(over: base)
            } ?? 0
        let selected = world.table[id]!.gain(over: base)
        if audit && !random {
            let winner = try trial.report().winner
            let actual =
                finals.first { $0.job.trial == winner }.map {
                    world.table[$0.job.index]!.gain(over: base)
                } ?? 0
            guard abs(actual - selected) < 0.00001 else {
                throw AppFailure("Oracle disagrees with protected promotion.")
            }
        }
        let fault = world.kind == .memory ? Bottleneck.memory : (world.kind == .retries ? .tool : nil)
        let pivot = fault.map { expected in
            trial.at(.pilot).dropFirst().prefix(3).contains { row in
                guard let bid = row.job.proposal?.proposal else { return false }
                return bid.pivot == expected
                    && bid.changed.contains(expected == .memory ? .cache : .routing)
            }
        }
        return Outcome(
            method: name, terrain: world.kind.rawValue, instance: instance,
            ceilingCount: world.ids.count, pilots: attempts.count,
            optimum: world.optimum, found: best, selected: selected, atTime: atTime, waste: waste,
            seconds: sim.total,
            firstGain: first, firstOptimum: optimal, stopsEarly: plateau, restarts: sim.restarts,
            builds: sim.builds,
            pivotCorrect: pivot, persisted: previous.count, selectedID: selected > 0 ? id : 0,
            order: attempts, methodUse: methods,
            comparison: try Orchestrator(trial).comparison?.result(trial))
    }
    // Identical archive for all strategies, paid for in a previous session.
    private func sharedHistory(_ plan: CampaignPlan) throws -> [PilotObservation] {
        var old = plan
        old.options.budget = 6
        old.options.protectedRun = false
        old.options.method = .grid
        old.options.planner =
            plan.options.planner?.compares == true
            ? .controlled : (plan.options.observes ? .observed : nil)
        var trial = Campaign(plan: old, prior: [])
        var sim = Simulator(world, salt: 71929)
        while let job = try trial.next() { trial.rows.append(sim.measure(job, plan: old)) }
        trial.finished = true
        let history = try Experience.history(plan, from: [trial])
        guard history.count == trial.at(.pilot).count else {
            throw AppFailure("Benchmark history did not transfer all pilot measurements.")
        }
        return history
    }
}
