import Foundation

enum Corpus: String, Codable, CaseIterable, Sendable {
    case quick, regression, broader, combined
    var count: Int {
        switch self {
        case .quick: 4
        case .regression: 14
        case .broader: 92
        case .combined: 106
        }
    }
    var label: String {
        switch self {
        case .quick: "Quick · 4"
        case .regression: "Regression · 14"
        case .broader: "Broader · 92"
        case .combined: "Combined · 106"
        }
    }
    func load() throws -> [Probe] {
        func read(_ name: String) throws -> [Probe] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "json") else {
                throw AppFailure("Benchmark fixtures are missing.")
            }
            return try JSONDecoder().decode([Probe].self, from: Data(contentsOf: url))
        }
        let legacy = try read("regression")
        let more = try read("extended")
        guard legacy.count == 14, more.count == 92 else {
            throw AppFailure("The benchmark suite changed.")
        }
        switch self {
        case .quick: return [legacy[0], legacy[2], legacy[12], legacy[13]]
        case .regression: return legacy
        case .broader: return more
        case .combined: return legacy + more
        }
    }
}
struct Probe: Codable, Sendable {
    let id, q: String
    let pattern, answer, tool: String?
    func accepts(_ turn: Turn) -> Bool {
        guard turn.state == .complete, !turn.actions.contains(where: { $0.hasPrefix("Output limit") })
        else { return false }
        if let tool, !tool.isEmpty, !turn.actions.contains(where: { $0.hasPrefix(tool + " · ") }) {
            return false
        }
        var text = turn.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        if let pattern {
            return text.trimmingCharacters(in: CharacterSet(charactersIn: "*")).range(
                of: pattern, options: [.caseInsensitive, .regularExpression]) != nil
        }
        if text.hasPrefix("```"), text.hasSuffix("```"), let i = text.firstIndex(of: "\n") {
            text = String(text[text.index(after: i)...].dropLast(3)).trimmingCharacters(
                in: .whitespacesAndNewlines)
        }
        for mark in ["**", "`", "$"] where text.hasPrefix(mark) && text.hasSuffix(mark) {
            text = String(text.dropFirst(mark.count).dropLast(mark.count)).trimmingCharacters(
                in: .whitespacesAndNewlines)
        }
        return text.lowercased() == answer?.lowercased()
    }
}
struct Trial: Codable, Hashable, Identifiable, Sendable {
    let profile: Profile
    let effort: Effort
    var id: String { profile.key + "-" + effort.rawValue }
    var label: String { profile.label + " · " + effort.label }
}

/// This Codable plan is the entire agent input surface. It has no paths, prompts, commands or URLs.
struct Experiment: Codable, Equatable, Sendable {
    var version = 1
    var weights: [Weights] = [.focus]
    var runtimes: [RuntimeChoice] = [.tuned]
    var formats: [Bool] = [false]
    var efforts: [Effort] = [.auto, .low]
    var corpus = Corpus.quick
    var repetitions = 1
    var minimumAccuracy = 100
    var maximumGiB = 22
    var quality = 50
    var latency = 35
    var memory = 5
    var firstText = 10
    var throughput: Int? = 0
    /// Auto finals contain a shortlist, not the Cartesian product of its axes.
    var shortlist: [Trial]?
    var trials: [Trial] {
        if let shortlist { return shortlist }
        var all: [Trial] = []
        for weight in Weights.allCases where weights.contains(weight) {
            for runtime in RuntimeChoice.allCases where runtimes.contains(runtime) {
                for kv in [false, true] where formats.contains(kv) {
                    for effort in Effort.allCases where efforts.contains(effort) {
                        all.append(
                            Trial(
                                profile: Profile(weights: weight, runtime: runtime, compactKV: kv),
                                effort: effort))
                    }
                }
            }
        }
        return all
    }
    var count: Int { trials.count * corpus.count * (1...3 ~= repetitions ? repetitions : 0) }
    func validate() throws {
        guard version == 1, (1...3).contains(repetitions), (0...100).contains(minimumAccuracy),
            (12...32).contains(maximumGiB),
            [quality, latency, memory, firstText, throughput ?? 0].allSatisfy({ (0...100).contains($0) }
            ),
            quality + latency + memory + firstText + (throughput ?? 0) > 0
        else { throw AppFailure("Choose valid limits and at least one scoring metric.") }
        guard !trials.isEmpty, trials.count <= 32, Set(trials.map(\.id)).count == trials.count,
            count <= 1600,
            Set(weights).count == weights.count, Set(runtimes).count == runtimes.count,
            Set(formats).count == formats.count, Set(efforts).count == efforts.count
        else {
            throw AppFailure(
                "Select each dimension once. A run can include 1–32 profiles and at most 1,600 measured replies."
            )
        }
    }
    static let capacity = 16 << 10
    static func importPlan(_ data: Data) throws -> Self {
        guard data.count <= capacity,
            let input = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { throw AppFailure("Choose a plan under 16 KB.") }
        let fields =
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(Self())) as? [String: Any]
        guard Set(input.keys) == Set(fields?.keys.map { $0 } ?? []) else {
            throw AppFailure(
                "The proposal has unknown or missing fields. Export an example to check the format.")
        }
        let plan = try JSONDecoder().decode(Self.self, from: data)
        guard plan.throughput != nil else { throw AppFailure("A throughput priority is required.") }
        try plan.validate()
        return plan
    }
}
struct TrialSample: Codable, Sendable {
    let prompt: String
    let pass: Int
    let correct: Bool
    let seconds, firstText, peakGiB: Double
    let decodeRate: Double?
    let thermal: String
    var emptyAnswer: Bool?
    var draftAcceptance: Double?
    var completionTokens: Int?
    var toolRetries: Int?
    var outputLimit: Bool?
    var deadline: Bool?
    var trace: RequestTrace?
    var visibleSeconds: Double?
    var splash: SplashSample?
    var validAcceptance: Bool { draftAcceptance.map { (0...1).contains($0) } ?? true }
}
struct TrialResult: Codable, Identifiable, Sendable {
    let trial: Trial
    var samples: [TrialSample] = []
    var id: String { trial.id }
    var acceptance: Double? { samples.last?.draftAcceptance }
    var total: Double { samples.reduce(0) { $0 + $1.seconds } }
    var hits: Int { samples.filter(\.correct).count }
    var accuracy: Double { Double(hits) / Double(max(1, samples.count)) }
    var peak: Double { samples.map(\.peakGiB).max() ?? 0 }
    var median: Double { Self.middle(samples.map(\.seconds)) }
    var speeds: [Double] { samples.compactMap(\.decodeRate).filter { $0.isFinite && $0 > 0 } }
    var first: Double { Self.middle(samples.map(\.firstText)) }
    static func middle(_ numbers: [Double]) -> Double {
        let sorted = numbers.sorted()
        guard !sorted.isEmpty else { return 0 }
        return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    }
    func score(_ plan: Experiment) -> Double? {
        guard samples.count == plan.corpus.count * plan.repetitions,
            hits * 100 >= plan.minimumAccuracy * samples.count,
            peak <= Double(plan.maximumGiB), peak > 0, median > 0, first > 0
        else { return nil }
        // Bounded utility curves and absolute anchors keep unrelated candidates from changing a score.
        let priority = plan.throughput ?? 0
        guard priority == 0 || !speeds.isEmpty else { return nil }
        let rate = Self.middle(speeds)
        let utility =
            Double(priority) * rate / (rate + 50) + Double(plan.quality) * accuracy + Double(
                plan.latency) / (1 + median / 2)
            + Double(plan.firstText) / (1 + first) + Double(plan.memory) / (1 + peak / 16)
        return
            (1_000_000 * utility
            / Double(plan.quality + plan.latency + plan.firstText + plan.memory + priority)).rounded()
            / 10000
    }
}
struct Measurement: Codable, Sendable {
    let date: Date
    let plan: Experiment
    let suiteSHA256: String
    let system: String
    let ramBytes: UInt64
    var results: [TrialResult] = []
    var finished = false
    var automatic: AutoEvidence?
    init(plan: Experiment, probes: [Probe]) throws {
        self.plan = plan
        date = Date()
        suiteSHA256 = try StudioFiles.fingerprint(probes)
        system = ProcessInfo.processInfo.operatingSystemVersionString
        ramBytes = ProcessInfo.processInfo.physicalMemory
    }
    var winner: TrialResult? {
        guard finished, Set(results.map(\.id)) == Set(plan.trials.map(\.id)),
            results.count == plan.trials.count
        else { return nil }
        if let automatic {
            guard (automatic.options.recheck == true) == (automatic.closingControl != nil) else {
                return nil
            }
            return AutoSelection.winner(
                results, plan: plan, protectRegression: automatic.options.protectRegression == true,
                closingControl: automatic.closingControl)
        }
        return results.filter { $0.score(plan) != nil }.sorted {
            let a = $0.score(plan) ?? 0
            let b = $1.score(plan) ?? 0
            if a != b { return a > b }
            if $0.hits != $1.hits { return $0.hits > $1.hits }
            return $0.id < $1.id
        }.first
    }
}

extension Measurement {
    /// Shared by the local agent tool and the history viewer. A report is evidence, not authority.
    func validateReplay() throws {
        try plan.validate()
        let invalid = AppFailure("Incomplete or inconsistent measurement set.")
        guard finished, results.count == plan.trials.count,
            Set(results.map(\.id)) == Set(plan.trials.map(\.id)),
            suiteSHA256.count == 64, suiteSHA256.allSatisfy(\.isHexDigit)
        else { throw invalid }
        guard (plan.shortlist == nil) == (automatic == nil) else { throw invalid }
        if let automatic {
            try automatic.validate(
                shortlist: results.map(\.trial), plan: plan,
                finalIDs: Set(results.flatMap(\.samples).map(\.prompt)))
        }
        var expected: Set<String>?
        var replayRows = results
        if let last = automatic?.closingControl {
            guard last.samples.map(\.prompt) == results.first?.samples.map(\.prompt),
                last.samples.map(\.pass) == results.first?.samples.map(\.pass)
            else { throw invalid }
            replayRows.append(last)
        }
        for row in replayRows {
            if automatic?.options.depth == .discovery {
                let sequence = row.samples.map(\.prompt)
                let order = Array(sequence.prefix(plan.corpus.count))
                let rotated =
                    Array(order.dropFirst(ProbeOrder.stride)) + Array(order.prefix(ProbeOrder.stride))
                guard sequence == order + rotated, sequence == results.first?.samples.map(\.prompt),
                    row.samples.enumerated().allSatisfy({
                        $0.element.pass == $0.offset / plan.corpus.count
                    })
                else { throw invalid }
            }
            guard row.samples.count == plan.repetitions * plan.corpus.count else { throw invalid }
            for sample in row.samples {
                guard sample.deadline != true, sample.validAcceptance,
                    sample.emptyAnswer != true || !sample.correct,
                    sample.seconds > 0, sample.firstText > 0, sample.peakGiB > 0,
                    !sample.prompt.isEmpty, sample.prompt.utf8.count <= 100,
                    sample.decodeRate.map({ $0.isFinite && $0 > 0 }) ?? true
                else { throw invalid }
            }
            for pass in 0..<plan.repetitions {
                let items = Set(row.samples.filter { $0.pass == pass }.map(\.prompt))
                if automatic?.options.depth == .discovery
                    && items.filter({ $0.hasPrefix("app-") }).count != 14
                {
                    throw invalid
                }
                guard items.count == plan.corpus.count, expected == nil || expected == items else {
                    throw invalid
                }
                expected = items
            }
        }
    }
}
