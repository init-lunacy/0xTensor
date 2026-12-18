import Foundation

/// Independent test driver. Only the typed policy reaches the optimizer.
@main enum Replication {
    static func main() throws {
        let bytes = try FileHandle.standardInput.readDocument(limit: ResearchProposal.capacity)
        let p = try ResearchProposal.parse(bytes)
        guard p.kind == .policy else {
            throw AppFailure("Only a policy can change the simulated scheduler.")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        for budget in [16, 64] {
            for block in 0..<(budget == 16 ? 16 : 4) {
                for (i, t) in Terrain.allCases.enumerated() {
                    let key = Landscape.hash(9_823_099 + UInt64(block * 4051 + i * 97))
                    let world = try Landscape(t, key: key)
                    var runner = Tournament(
                        world: world, instance: block, budget: budget, minutes: 0,
                        seed: Landscape.hash(key), finalists: budget == 16 ? 2 : 3, audit: true)
                    let base = try runner.run("3.4")
                    runner.research = p
                    let test = try runner.run("3.4")
                    guard base.optimum == test.optimum && base.ceilingCount == test.ceilingCount else {
                        throw AppFailure("Unpaired research case.")
                    }
                    struct Pair: Encodable {
                        let id: String
                        let budget: Int
                        let reference, proposal: Outcome
                    }
                    FileHandle.standardOutput.write(
                        try encoder.encode(
                            Pair(id: p.id, budget: budget, reference: base, proposal: test)) + Data([10])
                    )
                }
            }
        }
    }
}
