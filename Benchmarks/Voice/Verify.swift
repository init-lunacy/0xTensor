import Foundation

@main enum Verify {
    static func main() throws {
        let directory = URL(filePath: ".build/voice2/Replay")
        let bank = try Replay.load(directory)
        let standard = Priorities()
        let result = Recommendation(bank: bank, goals: standard, ratings: [:])
        print(result.summary)
        for race in [result.endpoints, result.interruptions] {
            print(race.trials, "configurations")
            for row in race.candidates {
                print(row.policy.label, row.summary, "upper bound", row.risk)
            }
        }
        for row in result.routes { print(row.key, row.description, "wrong early", row.wrongPrep, "net", row.net) }
        precondition(Recommendation(bank: bank, goals: standard, ratings: [:]).summary == result.summary)
        var patient = standard
        patient.patience = 640
        let other = Recommendation(bank: bank, goals: patient, ratings: [:])
        precondition(other.endpoints.best.policy.wait >= 640)
        let shuffled = DetectionRace(rows: bank.endpoints.reversed(), goals: standard, interruption: false)
        precondition(shuffled.best.policy.label == result.endpoints.best.policy.label)
        let alternate = bank.endpoints.map { row in
            Episode(id: row.id, positive: row.holdout ? !row.positive : row.positive,
                    holdout: row.holdout, traces: row.traces)
        }
        let blind = DetectionRace(rows: alternate, goals: standard, interruption: false)
        precondition(blind.best.policy.label == result.endpoints.best.policy.label)
        precondition(!blind.valid)
        let silence = [Float](repeating: 0, count: 8000)
        let voiced = [Float](repeating: 0.15, count: 16000)
        precondition(Cadence.measure(Array(repeating: (silence + silence, 5), count: 4)) == nil)
        let sample = voiced + silence + voiced
        precondition(Cadence.measure(Array(repeating: (sample, 6), count: 3))?.patience == 640)
        let short = silence + Array(voiced.prefix(3200)) + silence
        let long = silence + voiced + silence
        let spans = OverlapProfile([short, short, short, long, long, long])
        precondition(spans?.minimum == 240)
        precondition(OverlapProfile([short, short, short, short, short, short])?.minimum == nil)
        precondition(OverlapProfile([silence]) == nil)
        precondition(!result.rated)
        let votes = Dictionary(uniqueKeysWithValues: bank.voices.map { ($0.name, $0.id == bank.voices.last?.id ? 5 : 1) })
        var preference = standard
        preference.efficiency = 0
        preference.responsiveness = 0
        let bestVoice = Recommendation(bank: bank, goals: preference, ratings: votes)
        precondition(bestVoice.rated && bestVoice.voiceOrder[0].id == bank.voices.last?.id)
        func trial(speed: Double, match: Bool, count: Int = 32) -> String {
            let samples = (0..<count).map { i in
                Contention.Sample(id: i % 8, block: i / 8, rate: (8..<24).contains(i) ? speed : 100,
                                  first: 500, elapsed: 1000, memory: 18000, workerMiB: 160,
                                  correct: match, digest: String(repeating: "a", count: 64))
            }
            return Contention(status: "complete", workload: "test", samples: samples).verdict
        }
        precondition(trial(speed: 100, match: true).hasPrefix("Within"))
        precondition(trial(speed: 95, match: true).hasPrefix("Blocked"))
        precondition(!trial(speed: 101, match: false).hasPrefix("Within"))
        precondition(!trial(speed: 101, match: true, count: 31).hasPrefix("Within"))
        print("Verified replay, held-out isolation, calibration and crossover guards.")
    }
}
