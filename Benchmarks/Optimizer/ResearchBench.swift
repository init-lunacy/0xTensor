import Foundation

/// Fixed simulation inputs. Candidates can affect acquisition only. The oracle,
/// comparison, cost accounting and replay belong to the harness.
enum ResearchBench {
    static func check(_ p: ResearchProposal, development: Bool = false) throws -> ResearchCheck {
        try p.validate()
        switch p.kind {
        case .idea:
            return ResearchCheck(
                id: p.id, method: "review",
                summary:
                    "Concept only. A reviewed implementation and an independent measurement are needed.")
        case .recipe:
            var options = StudioOptions.current
            options.research = p
            let domain = try Domain(options)
            guard let id = domain.space.researchIndex, domain.admits(id),
                let target = try domain.space.trial(id).profile.discovery?.target, target == p.recipe
            else {
                throw AppFailure("Recipe did not round-trip through the builder.")
            }
            return ResearchCheck(
                id: p.id, method: "structure",
                summary:
                    "Recipe identity and builder limits verified. Performance is unknown until an isolated build and protected run.",
                recipeKey: target.name)
        case .policy:
            let blocks = development ? 1 : 4
            var sumA = 0.0
            var sumB = 0.0
            var baseCost = 0.0
            var newCost = 0.0
            var total = 0.0
            var wins = 0
            var losses = 0
            var changed = 0
            var groups = [String: Double]()
            let salt: UInt64 = development ? 660711 : 945613
            for block in 0..<blocks {
                for (index, kind) in Terrain.allCases.enumerated() {
                    let seed = Landscape.hash(salt + UInt64(block * 503 + index * 17))
                    let world = try Landscape(kind, key: seed)
                    var runner = Tournament(
                        world: world, instance: block, budget: 16, minutes: 0, seed: seed, finalists: 2,
                        audit: true)
                    let a = try runner.run("3.4")
                    runner.research = p
                    let b = try runner.run("3.4")
                    guard a.optimum == b.optimum, a.ceilingCount == b.ceilingCount, b.pilots <= 16,
                        b.order.first == 0, Set(b.order).count == b.pilots
                    else { throw AppFailure("Invalid research comparison.") }
                    sumA += a.selected
                    sumB += b.selected
                    total += a.optimum
                    baseCost += a.seconds
                    newCost += b.seconds
                    if a.order != b.order { changed += 1 }
                    if b.selected > a.selected + 1e-7 { wins += 1 }
                    if b.selected < a.selected - 1e-7 { losses += 1 }
                    groups[kind.rawValue, default: 0] += (b.selected - a.selected) / Double(blocks)
                }
            }
            guard total > 0 && baseCost > 0 else { throw AppFailure("No measurable comparison.") }
            return ResearchCheck(
                id: p.id, method: development ? "explore-v1" : "paired-v1",
                summary:
                    "Simulation only. Scores are percentages of available improvement retained after validation. Family changes are mean utility points.",
                comparison: .init(
                    cases: blocks * Terrain.allCases.count, better: wins, worse: losses,
                    changed: changed,
                    baseline: 100 * sumA / total, proposed: 100 * sumB / total,
                    costPercent: 100 * (newCost / baseCost - 1), families: groups))
        }
    }
}
