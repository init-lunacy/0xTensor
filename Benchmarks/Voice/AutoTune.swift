import Foundation

struct Priorities: Equatable, Sendable {
    var accuracy = 65.0
    var responsiveness = 55.0
    var efficiency = 40.0
    var patience = 160.0
    var falseLimit = 10.0
    var sensitivity = 50.0
    var minimumOverlap = 40
    var naturalness = 70.0
}

private func mean(_ values: [Double]) -> Double { values.reduce(0,+) / Double(values.count) }

struct Policy: Sendable {
    let model: String
    let threshold: Int
    let wait: Int
    var label: String { "\(model) · \(threshold)% · ≥\(wait) ms" }

    func evaluate(_ rows: [Episode], deadline: Int) -> Detection {
        var misses = 0, errors = 0, positives = 0
        var latencies = [Double](), costs = [Double]()
        for row in rows {
            let series = row.traces[model]!
            let hit = series.first { $0.elapsed >= wait && 100 * $0.probability >= Double(threshold) }
            let stop = hit?.elapsed ?? deadline
            costs.append(series.prefix { $0.elapsed <= stop }.reduce(0) { $0 + $1.compute })
            if row.positive {
                positives += 1
                if hit == nil { misses += 1 }
                latencies.append(Double(stop) + (hit?.compute ?? 0))
            } else if hit != nil { errors += 1 }
        }
        return Detection(policy: self, errors: errors, negatives: rows.count - positives,
                         misses: misses, positives: positives, latency: mean(latencies), cost: mean(costs))
    }
}

struct Detection: Sendable {
    let policy: Policy
    let errors, negatives, misses, positives: Int
    let latency, cost: Double
    var falseRate: Double { Double(errors) / Double(negatives) }
    var missRate: Double { Double(misses) / Double(positives) }
    var risk: Double { PairedStatistics.upperRisk(errors, of: negatives) }
    var summary: String {
        String(format: "%d/%d false · %d/%d missed · %.0f ms", errors, negatives, misses, positives, latency)
    }
    func loss(_ p: Priorities, interruption: Bool) -> Double {
        let weight = interruption ? p.sensitivity / 100 : 0.5
        return p.accuracy * ((1 - weight) * falseRate + weight * missRate) * 3 +
            p.responsiveness * latency / 1200 + p.efficiency * min(cost / 300, 1)
    }
}

struct DetectionRace: Sendable {
    let trials: Int
    let candidates: [Detection]
    let trainingPassed: Bool
    let limit: Double
    var best: Detection { candidates[0] }
    var valid: Bool { trainingPassed && best.falseRate <= limit && best.missRate <= 0.30 }

    init(rows: [Episode], goals: Priorities, interruption: Bool) {
        let train = rows.filter { !$0.holdout }
        let test = rows.filter(\.holdout)
        let budget = goals.falseLimit / 100
        let deadline = interruption ? 1000 : 1200
        // Derive timing candidates exclusively from the actual ticks and the chosen patience.
        var finalists = [(policy: Policy, loss: Double, valid: Bool)]()
        var count = 0
        for model in train[0].traces.keys.sorted() {
            let ticks = Set(train.flatMap { $0.traces[model]!.map(\.elapsed) }).sorted()
            let waits = ticks.filter { interruption ? ($0 >= goals.minimumOverlap && $0 <= 320) : Double($0) >= goals.patience }
            var scores = [(policy: Policy, loss: Double, valid: Bool)]()
            for wait in waits.isEmpty ? [ticks.last!] : waits {
                for level in stride(from: 10, through: 99, by: 1) {
                    let rule = Policy(model: model, threshold: level, wait: wait)
                    let metric = rule.evaluate(train, deadline: deadline)
                    let valid = metric.falseRate <= budget && metric.missRate <= 0.30
                    scores.append((rule, metric.loss(goals, interruption: interruption), valid))
                }
            }
            count += scores.count
            finalists.append(scores.sorted(by: Self.preferred)[0])
        }
        // Freeze order before opening the independent validation partition.
        finalists.sort(by: Self.preferred)
        candidates = finalists.map { $0.policy.evaluate(test, deadline: deadline) }
        trainingPassed = finalists[0].valid
        trials = count
        limit = budget
    }

    private static func preferred(_ a: (Policy, Double, Bool), _ b: (Policy, Double, Bool)) -> Bool {
        if a.2 != b.2 { return a.2 }
        if a.1 != b.1 { return a.1 < b.1 }
        return a.0.label < b.0.label
    }
}

struct RouteScore: Sendable {
    let name: String
    let prefix, hits, count, wrongPrep, changed: Int
    let latency, net: Double
    var key: String { "\(name) · \(prefix)%" }
    var accuracy: Double { Double(hits) / Double(count) }
    var description: String { String(format: "%d/%d routes · %.2f ms", hits, count, latency) }

    init(_ rows: [IntentTrial]) {
        name = rows[0].router
        prefix = rows[0].prefix
        count = rows.count
        hits = rows.filter { $0.final == $0.target }.count
        wrongPrep = rows.filter { $0.guess != $0.target }.count
        changed = rows.filter { $0.guess != $0.final }.count
        latency = mean(rows.map(\.decision))
        // Bound the useful compute by the cost of reusing a correct local template.
        // No time credit for speculative external calls, tool execution or model replies.
        net = mean(rows.map { ($0.guess == $0.final && $0.final == $0.target ? $0.prepare : -$0.prepare) - $0.early })
    }
}

struct Recommendation: Sendable {
    let endpoints, interruptions: DetectionRace
    let routes: [RouteScore]
    let speculative: Bool
    let allowRouting: Bool
    let protectedStatus: String
    let voiceOrder: [VoiceResult]
    let rated: Bool

    init(bank: Replay, goals: Priorities, ratings: [String: Int]) {
        endpoints = DetectionRace(rows: bank.endpoints, goals: goals, interruption: false)
        interruptions = DetectionRace(rows: bank.interruptions, goals: goals, interruption: true)
        let groups = Dictionary(grouping: bank.routing) { "\($0.router)|\($0.prefix)" }
        func cost(_ row: RouteScore) -> Double {
            goals.accuracy * (1 - row.accuracy) * 3 +
                goals.responsiveness * min(1, row.latency / 350) +
                goals.efficiency * min(1, max(0, -row.net / 350))
        }
        let ranked = groups.keys.sorted().map { key in
            RouteScore(groups[key]!.filter { !$0.holdout })
        }.sorted { cost($0) == cost($1) ? $0.key < $1.key : cost($0) < cost($1) }
        routes = ranked.map { score in
            RouteScore(groups["\(score.name)|\(score.prefix)"]!.filter(\.holdout))
        }
        allowRouting = [ranked[0], routes[0]].allSatisfy { (1 - $0.accuracy) * 100 <= goals.falseLimit }
        speculative = allowRouting && [ranked[0], routes[0]].allSatisfy { $0.net > 0 && $0.wrongPrep == 0 }
        protectedStatus = bank.contention.verdict
        let complete = bank.voices.allSatisfy { ratings[$0.name] != nil }
        rated = complete
        func voiceCost(_ v: VoiceResult) -> Double {
            let preference = complete ? Double(5 - (ratings[v.name] ?? 0)) / 4 : 0
            return goals.naturalness * preference + goals.efficiency * min(1, v.rtf) +
                goals.responsiveness * min(v.render / 3000, 1)
        }
        voiceOrder = bank.voices.sorted { a, b in
            if (a.rtf < 1) != (b.rtf < 1) { return a.rtf < 1 }
            return voiceCost(a) == voiceCost(b) ? a.name < b.name : voiceCost(a) < voiceCost(b)
        }
    }

    var summary: String {
        [
            "Voice Lab · replay only · no deployment",
            "End · " + endpoints.best.policy.label + " · " + endpoints.best.summary + (endpoints.valid ? "" : " · blocked"),
            "Interrupt · " + interruptions.best.policy.label + " · " + interruptions.best.summary + (interruptions.valid ? "" : " · blocked"),
            "Route · " + routes[0].name + " · " + routes[0].description + (allowRouting ? "" : " · defer to Max Plus"),
            "Speculation · " + (speculative ? "local templates eligible" : "off"),
            rated ? "Voice · " + voiceOrder[0].name : "Voice · awaiting blind ratings",
            "Max Plus · " + protectedStatus
        ].joined(separator: "\n")
    }
}
