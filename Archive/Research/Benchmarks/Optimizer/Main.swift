import Foundation

@main enum Benchmark {
    static func main() {
        do { try execute() } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
    static func execute() throws {
        var args = Array(CommandLine.arguments.dropFirst())
        let decisionMode = args.first == "decision"
        if decisionMode { args.removeFirst() }
        if args == ["mcp"] {
            var server = ResearchTransport()
            try server.serve()
            return
        }
        if args.first == "research" {
            try ResearchTransport.cli(Array(args.dropFirst()))
            return
        }
        if args == ["decision-test"] {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            FileHandle.standardOutput.write(try encoder.encode(DecisionRegression.run()))
            return
        }
        if args == ["calibration"] {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            FileHandle.standardOutput.write(try encoder.encode(Calibration.run()))
            return
        }
        if args == ["information"] {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            FileHandle.standardOutput.write(try encoder.encode(InformationStudy.evaluate()))
            return
        }
        if args.count == 2 && ["questions", "bank34"].contains(args[0]), let seed = UInt64(args[1]) {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            FileHandle.standardOutput.write(
                try encoder.encode(QuestionDesign(seed: seed, controlled: args[0] == "bank34").pool))
            return
        }
        if args.count == 2 && args[0] == "bounds", let revision = SearchRevision(rawValue: args[1]) {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            FileHandle.standardOutput.write(try encoder.encode(Bounds.evaluate(revision)))
            return
        }
        if args == ["archive"] {
            let d = try FileHandle.standardInput.readDocument(limit: 4 << 20)
            let e = JSONEncoder()
            e.outputFormatting = [.prettyPrinted, .sortedKeys]
            FileHandle.standardOutput.write(try e.encode(Archive.replay(d, revision: .efficient)))
            return
        }
        guard (7...8).contains(args.count), let partition = Partition(rawValue: args[0]),
            let start = Int(args[1]),
            let rounds = Int(args[2]), let budget = Int(args[3]), let minutes = Int(args[4]),
            (2...128).contains(budget), (0...1440).contains(minutes), start >= 0, rounds > 0,
            rounds <= 10000, start <= 10000 - rounds, ["warm", "cold"].contains(args[6])
        else {
            throw AppFailure(
                "Expected partition, start, count, pilots, minutes, strategies and history mode.")
        }
        guard let finalists = Int(args.count == 8 ? args[7] : "2"), (1...3).contains(finalists) else {
            throw AppFailure("Choose one to three finalists.")
        }
        let methods = args[5].split(separator: ",").map(String.init)
        guard !methods.isEmpty, methods.count <= 8, Set(methods).count == methods.count else {
            throw AppFailure("Select unique strategies.")
        }
        let terrain: [Terrain]
        let salt: UInt64
        switch partition {
        case .develop:
            terrain = Array(Terrain.allCases.prefix(8))
            salt = 183
        case .validation:
            terrain = Array(Terrain.allCases.prefix(8))
            salt = 9_700_991
        case .blind:
            terrain = Array(Terrain.allCases.prefix(8))
            salt = 81_299_473
        case .recipes:
            terrain = [.texture, .unstructured, .alternating, .mixed]
            salt = 97_122_921
        case .transfer:
            terrain = [.ceiling, .reversal, .specialist, .burst]
            salt = 37_027_263
        case .expanded:
            guard methods.allSatisfy({ SearchRevision(rawValue: $0)?.measuresItems == true }) else {
                throw AppFailure("Expanded controls require a compatible planner.")
            }
            terrain = [.additive, .memory, .mirage, .coupled]
            salt = 21_602_393
        case .expanse:
            terrain = [.additive, .memory, .mirage, .saddle]
            salt = 98_292_631
        case .stress:
            terrain = [.needle, .saddle, .switched, .shards]
            salt = 738713
        case .conflict:
            terrain = [.tradeoff, .narrow, .speedTrap, .jagged]
            salt = 76_355_289
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        for index in start..<(start + rounds) {
            for (i, t) in terrain.enumerated() {
                let key = Landscape.hash(salt &+ UInt64(index) * 2099 &+ UInt64(i) * 287)
                let world = try Landscape(
                    t, key: key, priorEnabled: args[6] == "warm", expanse: partition == .expanse,
                    expanded: partition == .expanded)
                let tournament = Tournament(
                    world: world, instance: index, budget: budget, minutes: minutes,
                    seed: UInt64(4181 * index + 42),
                    finalists: finalists,
                    audit: index % 1000 == 0
                        || ProcessInfo.processInfo.environment["STUDIO_AUDIT_ALL"] == "1",
                    decisionBenchmark: decisionMode)
                for m in methods {
                    let row = try tournament.run(m)
                    FileHandle.standardOutput.write(try encoder.encode(row) + Data([10]))
                }
            }
        }
    }
}
