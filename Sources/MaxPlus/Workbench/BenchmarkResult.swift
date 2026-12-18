import Foundation

struct BenchmarkRecord: Decodable, Sendable {
    let method, terrain: String
    let instance: Int
    let optimum, selected, found, seconds: Double
    let pilots: Int
    let stopsEarly: Bool
    let order: [Int]
}

struct BenchmarkResult: Sendable {
    struct Score: Identifiable, Sendable {
        let id: String
        let recovered, discovered, averageSeconds: Double
        let exact, possible, missedStops: Int
        init(_ method: String, _ rows: [BenchmarkRecord]) {
            id = method
            let maximum = rows.reduce(0) { $0 + $1.optimum }
            recovered = maximum > 0 ? rows.reduce(0) { $0 + $1.selected } / maximum : 0
            discovered = maximum > 0 ? rows.reduce(0) { $0 + $1.found } / maximum : 0
            averageSeconds = rows.reduce(0) { $0 + $1.seconds } / Double(max(1, rows.count))
            let opportunities = rows.filter { $0.optimum > 1e-7 }
            possible = opportunities.count
            exact = opportunities.filter { $0.optimum - $0.selected < 1e-7 }.count
            missedStops = rows.filter { $0.stopsEarly && $0.optimum > $0.found + 0.5 }.count
        }
    }
    static let methods = ["3.4", "3.3", "3.2", "3.1", "3.0", "coordinate", "random"]
    let rows: [BenchmarkRecord]
    let trials: Int
    let budget: Int
    let raw: Data
    let title: String
    let scores: [Score]
    init(_ records: [BenchmarkRecord], raw: Data, title: String, expected: Int, budget: Int) throws {
        let mismatch = AppFailure("The benchmark returned incomplete or mismatched evidence.")
        guard records.count == expected * Self.methods.count, expected > 0 else { throw mismatch }
        let groups = Dictionary(grouping: records) { "\($0.instance)-\($0.terrain)" }
        guard groups.count == expected else { throw mismatch }
        for values in groups.values {
            guard values.map(\.method) == Self.methods, Set(values.map(\.optimum)).count == 1,
                values.allSatisfy({ r in
                    r.selected >= 0 && r.selected <= r.found + 1e-7 && r.found <= r.optimum + 1e-7
                        && r.seconds > 0 && (2...budget).contains(r.pilots) && r.order.count == r.pilots
                        && Set(r.order).count == r.pilots
                })
            else { throw mismatch }
        }
        self.raw = raw
        self.title = title
        self.budget = budget
        rows = records
        trials = expected
        scores = Self.methods.map { name in Score(name, records.filter { $0.method == name }) }
    }
}
