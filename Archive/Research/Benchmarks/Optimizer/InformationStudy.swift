import Foundation

/// A separate test of item selection. Ordinary scheduler simulations keep
/// responses fixed by position, so they cannot evaluate changing questions.
enum InformationStudy {
    struct Summary: Encodable {
        let population, policy: String
        let cases, items: Int
        let pairSeparation, rankAgreement, selectionRegret: Double
    }
    private struct Totals {
        var split = 0, right = 0.0, pairs = 0, regret = 0.0
        mutating func add(_ rows: [StudioRow], truth: [Double]) {
            let answers = truth.indices.map { i in
                rows.filter { $0.job.index == i }.flatMap(\.result.samples).map(\.correct)
            }
            let scores = answers.map { $0.filter { $0 }.count }
            let best = scores.max()!
            let winners = truth.indices.filter { scores[$0] == best }
            regret += truth.max()! - winners.map { truth[$0] }.reduce(0, +) / Double(winners.count)
            for i in truth.indices {
                for j in 0..<i {
                    pairs += 1
                    split += zip(answers[i], answers[j]).filter { $0 != $1 }.count
                    if scores[i] == scores[j] {
                        right += 0.5
                    } else if (scores[i] > scores[j]) == (truth[i] > truth[j]) {
                        right += 1
                    }
                }
            }
        }
    }

    static func evaluate() throws -> [Summary] {
        let blocks = 1024
        let families = ProbeFamily.allCases
        let trials = try (0..<8).map(try ParameterSpace(.current).trial)
        var report = [Summary]()
        for (population, center, spread) in [
            ("weak", -2.0, 0.4), ("middle", 0, 0.4),
            ("strong", 2, 0.4), ("specialist", 0, 2.0),
        ] {
            var metrics = [[Totals]](repeating: [Totals](repeating: Totals(), count: 3), count: 3)
            for block in 0..<blocks {
                let seed = Landscape.hash(UInt64(block + 725609))
                let design = QuestionDesign(seed: seed)
                func unit(_ a: Int, _ b: Int, _ salt: Int) -> Double {
                    Landscape.unit(seed &+ UInt64(100003 * a + 101 * b + salt))
                }
                func probability(_ i: Int, _ family: Int, _ level: Int) -> Double {
                    let ability = center + 2 * unit(i, 0, 23) - 1
                    let focus = spread * (2 * unit(i, family, 37) - 1)
                    let difficulty = Double(level - 1) * 1.4 + unit(0, family, 43) - 0.5
                    return 1 / (1 + exp(difficulty - ability - focus))
                }
                // Expected score on a balanced exam, hidden from the design.
                let truth = trials.indices.map { i -> Double in
                    var sum = 0.0
                    for f in families.indices {
                        for l in 0...2 { sum += probability(i, f, l) }
                    }
                    return sum / Double(3 * families.count)
                }
                for mode in 0...2 {
                    var rows = [StudioRow]()
                    for (round, stage) in [Stage.pilot, .cut, .check].enumerated() {
                        var ids = design.questions(for: stage, in: rows)!
                        if round > 0 && mode == 0 {
                            let group = round == 1 ? [7, 8, 9, 10, 11, 0] : [7, 1, 2, 3, 4, 5]
                            ids = group.map { "measure2-\(seed)-\(round)-\(families[$0].rawValue)-1" }
                        } else if round > 0 && mode == 1 {
                            ids = ids.map { String($0.dropLast()) + "1" }
                        }
                        for (i, trial) in trials.enumerated() {
                            let samples = ids.map { key -> TrialSample in
                                let parts = key.split(separator: "-")
                                let family = families.firstIndex { $0.rawValue == parts[3] }!
                                let level = Int(parts[4])!
                                // Matched latent item draw across policies and levels.
                                let shared = unit(round, family, 59)
                                let draw =
                                    unit(round, family, 61) < 0.6
                                    ? shared : unit(i + 10 * round, family, 67)
                                let hit = draw < probability(i, family, level)
                                return TrialSample(
                                    prompt: key, pass: 0, correct: hit, seconds: 1,
                                    firstText: 0.2, peakGiB: 14, decodeRate: nil, thermal: "nominal")
                            }
                            rows.append(
                                .init(
                                    job: .init(stage: stage, index: i, trial: trial, screen: ids),
                                    result: .init(trial: trial, samples: samples), setupSeconds: 0,
                                    thermal: "nominal", power: "AC", lowPower: false))
                        }
                        metrics[mode][round].add(rows, truth: truth)
                    }
                }
            }
            for (m, policy) in ["fixed", "familyOnly", "adaptive"].enumerated() {
                for (k, n) in [8, 14, 20].enumerated() {
                    let t = metrics[m][k]
                    report.append(
                        .init(
                            population: population, policy: policy, cases: blocks, items: n,
                            pairSeparation: Double(t.split) / Double(n * t.pairs),
                            rankAgreement: t.right / Double(t.pairs),
                            selectionRegret: t.regret / Double(blocks)))
                }
            }
        }
        return report
    }
}
