import Foundation

#if DEBUG
    extension OptimizationLab {
        func verifyDiscovery(_ engine: Engine) async throws {
            try ModelBuilder.checkDiscoveryInputs(engine.root)
            guard let url = Bundle.main.url(forResource: "screening", withExtension: "json") else {
                throw AppFailure("Missing screening probes")
            }
            let pilot = try JSONDecoder().decode([Probe].self, from: Data(contentsOf: url))
            var profile = Profile(routing: .apex)
            profile.discovery = DiscoveryRecipe(
                target: .init(high: 22, strength: 85, family: .all), selector: 50, verifyAll: true,
                gpu: 90)
            defer { engine.stop() }
            var done = 0
            try await calibrate(.focus, root: engine.root, recipe: profile.discovery)
            let row = try await evaluate(
                Trial(profile: profile, effort: .auto), probes: Array(pilot.prefix(8)), passes: 1,
                engine: engine, stage: "Discovery smoke", done: &done, total: 16)
            print(
                "Pilot \(row.hits)/8 in \(row.total)s, peak \(row.peak) GiB, draft acceptance \(String(describing:row.acceptance))"
            )
            guard row.samples.count == 8, row.hits > 0, row.peak > 0 else {
                throw AppFailure("Pilot failed")
            }
            try await engine.drain()
            let next = try FeedbackSearch.next([row], plan: Experiment())
            guard let recipe = next.trial.profile.discovery, recipe.target != profile.discovery?.target
            else {
                throw AppFailure("Refinement reused the same target.")
            }
            print(next.reason)
            try await calibrate(.focus, root: engine.root, recipe: recipe)
            let child = try await evaluate(
                next.trial, probes: Array(pilot.prefix(8)), passes: 1,
                engine: engine, stage: "Discovery refinement", done: &done, total: 16)
            guard child.samples.count == 8, child.peak > 0 else {
                throw AppFailure("Incomplete refinement")
            }
            print(
                "Refinement \(child.id) \(child.hits)/8 in \(child.total)s, peak \(child.peak) GiB, draft acceptance \(String(describing:child.acceptance))"
            )
            try await engine.drain()
            try await engine.activate(Profile())
            try await engine.drain()
        }
    }
#endif
