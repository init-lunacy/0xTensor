import Foundation

/// Revision changes whenever ranking units, repeat unit, guards or sampling change.
/// This is a finite workload. Task resampling cannot measure launch-to-launch noise.
enum TuneCalibration {
    static let original = "paired106.v1"
    static let revision = "paired106.v2"
    static let seed: UInt64 = 31_415_926
    static let draws = 1_000
    static let maximumDrift = 0.15
    static let tailAllowance = 0.05
}

/// Totals preserve paired relationships when resampling the two orders together.
private struct Totals {
    var time = 0.0, first = 0.0, correct = 0.0, count = 0.0

    mutating func add(_ sample: TrialSample) {
        time += sample.seconds
        first += sample.visibleSeconds ?? 0
        correct += sample.correct ? 1 : 0
        count += 1
    }

    mutating func add(_ other: Self) {
        time += other.time
        first += other.first
        correct += other.correct
        count += other.count
    }
}

struct TuneComparison: Codable, Sendable {
    let gain, lower, upper, completionCostUpper: Double
    let lost, gained: [String]
    let violation: String?

    static func measure(_ candidate: TrialResult, against control: TrialResult,
                        plan: CampaignPlan, draws: Int = TuneCalibration.draws) -> Self? {
        guard let policy = plan.intent?.preferences, draws >= 40 else { return nil }
        let count = plan.finalIDs.count
        guard candidate.samples.count == count * 2, control.samples.count == count * 2,
              policy.canMeasure(candidate), policy.canMeasure(control) else { return nil }
        var pairs = Array(repeating: (Totals(), Totals()), count: count)
        var a = Totals(), b = Totals()
        var lost = [String](), gained = [String]()
        var violation: String?
        let tools = Set(plan.toolIDs ?? [])
        for pass in 0..<2 {
            var losses = 0, hits = 0
            for i in 0..<count {
                let position = pass * count + i
                let x = candidate.samples[position], y = control.samples[position]
                let index = ProbeOrder.index(i, pass: pass, count: count)
                guard x.prompt == plan.finalIDs[index], x.prompt == y.prompt,
                      x.pass == pass, y.pass == pass else { return nil }
                pairs[index].0.add(x)
                pairs[index].1.add(y)
                a.add(x)
                b.add(y)
                if x.correct { hits += 1 }
                let id = "\(x.prompt) · pass \(pass + 1)"
                if !x.correct && y.correct {
                    lost.append(id)
                    losses += 1
                    if x.prompt.hasPrefix("app-") || tools.contains(x.prompt) {
                        violation = "A protected answer or tool check was lost."
                    }
                } else if x.correct && !y.correct { gained.append(id) }
            }
            if losses * 100 > policy.lossPoints * count {
                violation = violation ?? "More new misses than allowed on pass \(pass + 1)."
            }
            if hits == 0 || hits * 100 < policy.accuracyFloor * count {
                violation = "The accuracy floor was missed on pass \(pass + 1)."
            }
        }
        if policy.failureIncreased(candidate, control) {
            violation = "Tool retries, empty replies or truncations increased."
        }
        if policy.tail(candidate) > policy.tail(control) * (1 + TuneCalibration.tailAllowance) {
            violation = "The 95th-percentile completion time rose by more than 5%."
        }
        if candidate.peak > Double(policy.maximumGiB) { violation = "Memory ceiling exceeded." }
        let memoryGain = 1 - candidate.peak / control.peak
        var rng = StudioRandom(state: TuneCalibration.seed)
        var gains = [Double](), costs = [Double]()
        gains.reserveCapacity(draws)
        costs.reserveCapacity(draws)
        for _ in 0..<draws {
            var x = Totals(), y = Totals()
            for _ in pairs {
                let pair = pairs[rng.pick(count)]
                x.add(pair.0)
                y.add(pair.1)
            }
            gains.append(policy.score(x, y, memoryGain))
            costs.append(x.time / y.time - 1)
        }
        gains.sort()
        costs.sort()
        let lo = draws / 40 - 1, hi = draws - draws / 40 - 1
        guard gains.allSatisfy(\.isFinite), costs.allSatisfy(\.isFinite) else { return nil }
        return Self(gain: policy.score(a, b, memoryGain), lower: gains[lo], upper: gains[hi],
                    completionCostUpper: costs[hi], lost: lost, gained: gained, violation: violation)
    }
}

extension TunePreferences {
    /// One unit = 10% completion, 20% first text, 1 pp accuracy, 10% peak.
    /// A fixed scale keeps unrelated candidates from changing this ordering.
    fileprivate func score(_ a: Totals, _ b: Totals, _ memoryGain: Double) -> Double {
        let speed = Double(completion) * 10 * (1 - a.time / b.time)
        let first = firstText == 0 ? 0 : Double(firstText) * 5 * (1 - a.first / b.first)
        let accuracy = Double(quality) * 100 * (a.correct - b.correct) / a.count
        return (speed + first + accuracy + Double(memory) * 10 * memoryGain) / Double(weights.reduce(0, +))
    }

    func canMeasure(_ result: TrialResult) -> Bool {
        !result.samples.isEmpty && result.samples.allSatisfy {
            $0.deadline != true && $0.seconds > 0 && $0.peakGiB > 0
                && (firstText == 0 || ($0.visibleSeconds ?? 0) > 0)
        }
    }

    func score(_ result: TrialResult, against base: TrialResult) -> Double? {
        guard canMeasure(result), canMeasure(base), result.samples.count == base.samples.count else { return nil }
        var a = Totals(), b = Totals()
        for sample in result.samples { a.add(sample) }
        for sample in base.samples { b.add(sample) }
        let value = score(a, b, 1 - result.peak / base.peak)
        return value.isFinite ? value : nil
    }

    func failureIncreased(_ result: TrialResult, _ base: TrialResult) -> Bool {
        func retries(_ r: TrialResult) -> Int { r.samples.reduce(0) { $0 + ($1.toolRetries ?? 0) } }
        return retries(result) > retries(base)
            || result.samples.count(where: { $0.emptyAnswer == true }) > base.samples.count(where: { $0.emptyAnswer == true })
            || result.samples.count(where: { $0.outputLimit == true }) > base.samples.count(where: { $0.outputLimit == true })
    }

    func tail(_ result: TrialResult) -> Double {
        let times = result.samples.map(\.seconds).sorted()
        return times[max(0, Int(ceil(Double(times.count) * 0.95)) - 1)]
    }

    func stable(_ a: TrialResult, _ b: TrialResult) -> Bool {
        func close(_ x: Double, _ y: Double) -> Bool {
            max(x,y) <= min(x,y) * (1 + TuneCalibration.maximumDrift)
        }
        guard canMeasure(a), canMeasure(b), close(a.total, b.total) else { return false }
        if firstText > 0 {
            guard let x = ProfileProof.Goal.firstText.mean(a), let y = ProfileProof.Goal.firstText.mean(b),
                  close(x,y) else { return false }
        }
        return memory == 0 || close(a.peak, b.peak)
    }

    var floor: Double {
        firstText > 0 && firstText == weights.reduce(0, +) ? Double(minimumGain) / 20 : Double(minimumGain) / 10
    }
}
