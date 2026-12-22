import Foundation

struct ObservationPoint: Decodable, Sendable {
    let elapsed: Int
    let probability: Double
    let compute: Double

    init(from decoder: Decoder) throws {
        var values = try decoder.unkeyedContainer()
        elapsed = try values.decode(Int.self)
        probability = try values.decode(Double.self)
        compute = try values.decode(Double.self)
        guard values.isAtEnd, (1...5000).contains(elapsed), (0...1).contains(probability),
              compute.isFinite, compute >= 0 else { throw ReplayError.invalid }
    }
}

enum ReplayError: Error { case invalid }

struct Episode: Decodable, Sendable {
    let id: String
    let positive, holdout: Bool
    let traces: [String: [ObservationPoint]]
}

struct IntentTrial: Decodable, Sendable {
    let id, target, router, guess, final: String
    let prefix: Int
    let holdout: Bool
    let decision, early, prepare: Double
}

struct VoiceResult: Decodable, Sendable, Identifiable {
    let name: String
    let files: [String]
    let setup, first, render, rtf: Double
    var id: String { name }
}

struct Replay: Decodable, Sendable {
    let version: Int
    let endpoints, interruptions: [Episode]
    let routing: [IntentTrial]
    let voices: [VoiceResult]
    let contention: Contention
    let machine, stamp: String

    static func load(_ directory: URL) throws -> Replay {
        let data = try Data(contentsOf: directory.appending(path: "report.json"))
        let bank = try JSONDecoder().decode(Self.self, from: data)
        guard bank.version == 1, bank.voices.count >= 2,
              Set(bank.voices.map(\.id)).count == bank.voices.count,
              let count = bank.voices.first?.files.count, count >= 2,
              bank.voices.allSatisfy({ v in
                  v.files.count == count && v.rtf > 0 && v.render > 0 &&
                  v.files.allSatisfy { file in
                      file.range(of: #"^sample-\d+-\d+\.wav$"#, options: .regularExpression) != nil &&
                      FileManager.default.fileExists(atPath: directory.appending(path: file).path)
                  }
              }) else { throw ReplayError.invalid }
        for batch in [bank.endpoints, bank.interruptions] {
            guard let keys = batch.first?.traces.keys, !keys.isEmpty,
                  Set(batch.map(\.id)).count == batch.count else { throw ReplayError.invalid }
            for row in batch {
                guard row.traces.keys == keys, row.traces.values.allSatisfy({ series in
                    !series.isEmpty && zip(series, series.dropFirst()).allSatisfy { $0.elapsed < $1.elapsed }
                }) else { throw ReplayError.invalid }
            }
            for held in [false, true] {
                for label in [false, true] where batch.filter({ $0.holdout == held && $0.positive == label }).count < 4 {
                    throw ReplayError.invalid
                }
            }
        }
        let groups = Dictionary(grouping: bank.routing) { "\($0.router)|\($0.prefix)" }
        let labels = Set(bank.routing.map(\.id))
        guard !groups.isEmpty, !labels.isEmpty,
              groups.values.allSatisfy({ rows in
                  rows.count == labels.count && Set(rows.map(\.id)) == labels &&
                  rows.contains(where: \.holdout) && rows.contains(where: { !$0.holdout }) &&
                  rows.allSatisfy { $0.decision >= 0 && $0.early >= 0 && $0.prepare >= 0 && (1..<100).contains($0.prefix) }
              }) else { throw ReplayError.invalid }
        let prompts = Dictionary(grouping: bank.routing, by: \.id)
        for rows in prompts.values {
            let first = rows[0]
            for row in rows where row.holdout != first.holdout || row.target != first.target {
                throw ReplayError.invalid
            }
        }
        return bank
    }
}

struct Contention: Decodable, Sendable {
    struct Sample: Decodable, Sendable {
        let id, block: Int
        let rate, first, elapsed, memory: Double
        let workerMiB: Int?
        let correct: Bool
        let digest: String
    }
    let status, workload: String
    let samples: [Sample]

    var verdict: String {
        guard status == "complete" else { return status }
        let n = samples.count / 4
        guard (8...20).contains(n), samples.count == n * 4 else { return "Incomplete crossover" }
        var rate = [Double](), first = [Double](), elapsed = [Double]()
        for i in 0..<n {
            let rows = samples.filter { $0.id == i }.sorted { $0.block < $1.block }
            guard rows.map(\.block) == [0,1,2,3], rows.allSatisfy({
                $0.correct && $0.rate > 0 && $0.first > 0 && $0.elapsed > 0 && $0.memory > 0 &&
                $0.digest.count == 64 && $0.digest == rows[0].digest &&
                (![1,2].contains($0.block) || (1...400).contains($0.workerMiB ?? 0))
            }) else { return "Blocked · reply mismatch or missing evidence" }
            func change(_ field: KeyPath<Sample, Double>) -> Double {
                let x = rows.map { $0[keyPath: field] }
                return 100 * (sqrt((x[1] / x[0]) * (x[2] / x[3])) - 1)
            }
            rate.append(change(\.rate))
            first.append(change(\.first))
            elapsed.append(change(\.elapsed))
        }
        let speed = MedianBand(rate), delay = MedianBand(first), total = MedianBand(elapsed)
        let pass = speed.lower >= -3 && delay.upper <= 5 && total.upper <= 5
        return (pass ? "Within limits" : "Blocked · regression or uncertainty") +
            String(format: "\nDecode %+.1f%% · first text %+.1f%% · total %+.1f%%\nBounds %+.1f%% / %+.1f%% / %+.1f%%",
                   speed.median, delay.median, total.median, speed.lower, delay.upper, total.upper)
    }
}
