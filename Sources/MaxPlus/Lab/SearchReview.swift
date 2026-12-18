import Foundation

/// A local plateau is a signal to change the search space, never evidence of a hardware limit.
struct SearchReview: Codable, Sendable {
    struct Step: Codable, Sendable {
        let trial, parent, reason: String
        let recovered, lost: [String]
        let timeRatio: Double
        let improved: Bool
    }
    struct Finding: Codable, Sendable {
        let prompt: String
        let misses, failedTools, timeouts, outputLimits: Int
        let secondsLost: Double
    }
    let findings: [Finding]
    let steps: [Step]
    let persistentMisses: [String]
    let deadlineCount: Int
    let toolErrors: Int
    let plateau: Bool

    init(_ evidence: AutoEvidence, plan: Experiment) throws {
        guard evidence.options.searchVersion == 2 else {
            throw AppFailure("Choose a version 2 discovery run.")
        }
        try Discovery.verify(evidence, plan: plan, complete: true)
        let rows = evidence.pilots
        var trace = [Step]()
        for i in Discovery.seeds.count..<rows.count {
            let previous = Array(rows.prefix(i))
            let proposed = try Discovery.next(previous, plan: plan)
            guard let parent = previous.first(where: { $0.trial == proposed.parent }) else {
                throw AppFailure("Missing refinement parent.")
            }
            let child = rows[i]
            let delta = PilotChange(child, parent)
            let better =
                delta.improved && child.peak <= Double(plan.maximumGiB)
                && !child.samples.contains { $0.deadline == true }
                && AutoSelection.utility(child, plan) > AutoSelection.utility(parent, plan)
            trace.append(
                Step(
                    trial: child.id, parent: parent.id, reason: proposed.reason,
                    recovered: delta.recovered, lost: delta.lost, timeRatio: delta.timeRatio,
                    improved: better))
        }
        steps = trace
        let failures = Dictionary(grouping: rows.flatMap(\.samples).filter { !$0.correct }, by: \.prompt)
        findings = failures.map { id, samples in
            Finding(
                prompt: id, misses: samples.count,
                failedTools: samples.filter { ($0.toolRetries ?? 0) > 0 }.count,
                timeouts: samples.filter { $0.deadline == true }.count,
                outputLimits: samples.filter { $0.outputLimit == true }.count,
                secondsLost: samples.reduce(0) { $0 + $1.seconds })
        }.sorted {
            $0.secondsLost == $1.secondsLost ? $0.prompt < $1.prompt : $0.secondsLost > $1.secondsLost
        }
        let leaders = AdaptiveScreen.ordered(rows, plan: plan, size: 8).prefix(3)
        persistentMisses = AdaptiveScreen.ids.prefix(8).filter { id in
            leaders.count == 3
                && leaders.allSatisfy { row in row.samples.contains { $0.prompt == id && !$0.correct } }
        }
        deadlineCount = rows.flatMap(\.samples).filter { $0.deadline == true }.count
        toolErrors = rows.flatMap(\.samples).reduce(0) { $0 + min(5, max(0, $1.toolRetries ?? 0)) }
        plateau = trace.count >= 3 && !trace.suffix(3).contains(where: \.improved)
    }
}

extension Measurement {
    /// Require two distinct, comparable, independently screened and protected runs.
    /// A reused checkpoint, an incomplete run or a missing control cannot count.
    func agentReview(in history: [Measurement]) -> Bool {
        func stalled(_ run: Measurement) -> Bool {
            guard run.finished, let evidence = run.automatic, evidence.options.searchVersion == 2,
                evidence.screeningSource == nil, (try? run.validateReplay()) != nil,
                run.winner?.trial == AutoSelection.baseline
            else { return false }
            return (try? SearchReview(evidence, plan: run.plan).plateau) == true
        }
        guard stalled(self) else { return false }
        var goals = plan
        goals.shortlist = nil
        let previous = history.filter { run in
            var other = run.plan
            other.shortlist = nil
            return run.date < date && run.finished && run.suiteSHA256 == suiteSHA256
                && run.system == system && run.ramBytes == ramBytes && other == goals
                && run.automatic?.options == automatic?.options
                && run.automatic?.pilotSHA256 == automatic?.pilotSHA256
        }.max { $0.date < $1.date }
        guard let previous, previous.results.first?.total != results.first?.total else { return false }
        return stalled(previous)
    }
}
