import Foundation

/// All differences refer to the same ordered questions. The optimizer only
/// uses a robust estimate during discovery. Validation uses the raw timings.
struct MatchedSample {
    let ratio, rawRatio, noise, disagreement: Double
    let wins, gains, losses: Int

    // Small differences do not justify reweighting. Preserve at least
    // one fifth of the observed total even when a single prompt dominates.
    var robustWeight: Double {
        min(0.8, max(0, abs(log(ratio / rawRatio)) - 0.05) * 4)
    }
    var discoveryRatio: Double { (1 - robustWeight) * rawRatio + robustWeight * ratio }

    init?(_ row: TrialResult, against base: TrialResult, goals: Experiment) {
        let pairs = Array(zip(row.samples, base.samples))
        guard !pairs.isEmpty, row.samples.count == base.samples.count,
            pairs.allSatisfy({ x, y in
                x.prompt == y.prompt && x.pass == y.pass && x.seconds > 0 && y.seconds > 0
                    && x.deadline != true && y.deadline != true
            })
        else { return nil }
        let logTimes = pairs.map { log($0.seconds / $1.seconds) }
        let median = TrialResult.middle(logTimes)
        let mad = TrialResult.middle(logTimes.map { abs($0 - median) })
        let radius = max(0.05, 3 * 1.4826 * mad)
        let n = Double(pairs.count)
        ratio = exp(logTimes.reduce(0.0) { $0 + min(median + radius, max(median - radius, $1)) } / n)
        rawRatio = row.total / base.total
        wins = pairs.filter { $0.seconds < $1.seconds }.count
        gains = pairs.filter { $0.correct && !$1.correct }.count
        losses = pairs.filter { !$0.correct && $1.correct }.count
        disagreement = Double(gains + losses) / n
        let scale = max(
            1,
            Double(
                goals.quality + goals.latency + goals.firstText + goals.memory + (goals.throughput ?? 0))
        )
        let q = Double(goals.quality) / scale
        let t = Double(goals.latency + goals.firstText) / scale
        let difference = Double(gains - losses) / n
        noise =
            (q * q * max(0, disagreement - difference * difference) + t * t * min(1, mad * mad))
            / max(1, n - 1)
    }
}

/// Only compare identical profiles and pilot items. Experience has already
/// checked the model, engine, hardware, bank fingerprint and prompt order.
struct RepeatEvidence {
    private var items = [String: (pairs: Int, flips: Int)]()
    var pairs: Int { items.values.reduce(0) { $0 + $1.pairs } }
    var flips: Int { items.values.reduce(0) { $0 + $1.flips } }
    init(rows: [StudioRow], prior: [PilotObservation]) {
        guard !prior.isEmpty else { return }
        var lookup = [Int: UInt8]()
        for entry in prior { lookup[entry.index] = entry.previousHits }
        for row in rows where row.job.stage == .pilot {
            guard let bits = lookup[row.job.index] else { continue }
            for (i, sample) in row.result.samples.prefix(8).enumerated()
            where sample.deadline != true && sample.outputLimit != true {
                items[sample.prompt, default: (0, 0)].pairs += 1
                if ((bits & (1 << i)) != 0) != sample.correct {
                    items[sample.prompt, default: (0, 0)].flips += 1
                }
            }
        }
    }
    func confidence(_ prompt: String) -> Double {
        guard let item = items[prompt] else { return 1 }
        return 1 - Double(item.flips) / Double(item.pairs + 1)
    }
}

struct ObservationSummary: Codable, Sendable {
    let repeatedPairs, changedAnswers: Int?
    let rows, probes, separating, saturated, floor, capped: Int
    let p90Seconds: Double
    let firstReasoning, firstContent, p90Gap, cacheFraction, reasoningFraction: Double?
    let applied, measured: Int
    init(_ campaign: Campaign) {
        let repeated = RepeatEvidence(rows: campaign.rows, prior: campaign.prior)
        repeatedPairs = repeated.pairs
        changedAnswers = repeated.flips
        let screening = campaign.rows.filter { !$0.job.stage.full && $0.job.stage != .crossover }
        let samples = screening.flatMap(\.result.samples)
        let comparable = samples.filter { $0.deadline != true && $0.outputLimit != true }
        let groups = Dictionary(grouping: comparable, by: \.prompt).values.filter { $0.count >= 2 }
        let counts = groups.map { $0.filter(\.correct).count }
        rows = screening.count
        probes = groups.count
        let easy = groups.filter { $0.allSatisfy(\.correct) }.count
        let hard = counts.filter { $0 == 0 }.count
        saturated = easy
        floor = hard
        separating = groups.count - easy - hard
        capped = samples.count - comparable.count
        func p90(_ data: [Double]) -> Double? {
            guard !data.isEmpty else { return nil }
            return data.sorted()[(9 * data.count - 1) / 10]
        }
        func median(_ data: [Double]) -> Double? { data.isEmpty ? nil : TrialResult.middle(data) }
        p90Seconds = p90(samples.map(\.seconds)) ?? 0
        let traces = samples.compactMap(\.trace)
        firstReasoning = median(traces.compactMap(\.firstReasoning))
        firstContent = median(traces.compactMap(\.firstVisible))
        p90Gap = p90(traces.compactMap(\.longestGap))
        func fraction(_ key: KeyPath<RequestTrace, Int?>, _ total: KeyPath<RequestTrace, Int?>)
            -> Double?
        {
            var a = 0.0
            var b = 0.0
            for trace in traces {
                guard let part = trace[keyPath: key], let whole = trace[keyPath: total], whole > 0,
                    part <= whole
                else { continue }
                a += Double(part)
                b += Double(whole)
            }
            return b > 0 ? a / b : nil
        }
        cacheFraction = fraction(\.cached, \.input)
        reasoningFraction = fraction(\.reasoning, \.generated)
        applied = traces.filter { ($0.appliedBudgets ?? 0) > 0 }.count
        measured = traces.filter { $0.appliedBudgets != nil }.count
    }
}

extension TrialResult {
    var allowanceDirection: Int? {
        let traces = samples.compactMap(\.trace).filter { ($0.appliedBudgets ?? 0) > 0 }
        guard traces.count >= 2 else { return nil }
        let ratios = traces.compactMap { t -> Double? in
            guard let r = t.reasoning,
                let limit = t.forwardedTokens ?? (t.appliedBudgets == 1 ? t.limit : nil), limit > 0
            else { return nil }
            return Double(r) / Double(limit)
        }
        guard ratios.count >= 2 else { return nil }
        if ratios.contains(where: { $0 >= 0.9 }) && hits < samples.count { return 150 }
        if TrialResult.middle(ratios) >= 0.5 { return 50 }
        return nil
    }
}
