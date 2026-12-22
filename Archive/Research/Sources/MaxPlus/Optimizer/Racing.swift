import Foundation

/// Screen on independent nested evidence. Replaying the same completed stage
/// must always produce the same order regardless of later observations.
struct Racing {
    let run: Campaign
    private struct Entry {
        let id: Int
        let points: Double
        let hits: Int
        let relativeTime: Double
        var overlap = 0.0
        func priority(_ scale: Double) -> Double {
            points - min(4, overlap) * scale * 10
        }
    }

    /// Heterogeneous prompts can make the entire follow-up set slower.
    /// Compare that change with peers measured through the same stage only.
    private func sharedShift(_ evidence: [Int: [StudioRow]], stage: Stage) -> Double? {
        guard run.plan.options.useJointSearch else { return nil }
        let pilots = run.at(.pilot)
        let variable = pilots.filter { row in
            let times = row.result.samples.map(\.seconds)
            return (times.max() ?? 0) > 1.9 * (times.min() ?? 0)
        }
        guard variable.count * 2 >= pilots.count else { return nil }
        guard stage != .pilot else { return 1 }
        let shifts = evidence.values.compactMap { rows -> Double? in
            let samples = rows.flatMap(\.result.samples)
            guard samples.count == stage.range.upperBound else { return nil }
            let first = samples.prefix(8).reduce(0.0) { $0 + $1.seconds } / 8
            let next = samples.dropFirst(8).reduce(0.0) { $0 + $1.seconds } / Double(samples.count - 8)
            return next / max(1e-6, first)
        }
        return shifts.count >= 2 ? max(1, TrialResult.middle(shifts)) : 1
    }

    func shortlist(_ stage: Stage, limit: Int) -> [Int] {
        guard limit > 0, let control = run.at(.pilot).first?.result else { return [] }
        let goals = run.plan.goals
        let scale =
            Double(
                goals.quality + goals.latency + goals.memory + goals.firstText + (goals.throughput ?? 0))
            / 100
        let upper = stage.range.upperBound
        let evidence = Dictionary(
            grouping: run.rows.filter {
                !$0.job.stage.full && $0.job.stage.range.upperBound <= upper
            }, by: { $0.job.index })
        // The origin receives its own protected validation. Keep every
        // follow-up slot available for alternatives.
        let shift = sharedShift(evidence, stage: stage)
        var scores = [Entry]()
        for item in run.at(stage) where item.job.index != 0 {
            let samples = (evidence[item.job.index] ?? []).flatMap(\.result.samples)
            let trial = item.job.trial
            let result = TrialResult(trial: trial, samples: samples)
            guard samples.count == upper,
                !samples.contains(where: { $0.deadline == true || $0.outputLimit == true }),
                result.peak > 0, result.peak <= Double(goals.maximumGiB),
                (goals.throughput ?? 0) == 0 || !result.speeds.isEmpty
            else { continue }
            let pilot = TrialResult(trial: trial, samples: Array(samples.prefix(8)))
            let pair =
                run.plan.options.observes ? MatchedSample(pilot, against: control, goals: goals) : nil
            let raw = pilot.total / max(1e-6, control.total)
            let ratio = pair?.discoveryRatio ?? raw
            var points = AutoSelection.utility(result, goals)
            // Soft penalties in points per 100 weight units. These cannot
            // override the independent quality and timing vetoes.
            var penalty = 6 * Double(max(0, control.hits - pilot.hits)) + 100 * max(0, ratio - 1)
            if stage != .pilot {
                let fresh = TrialResult(trial: trial, samples: Array(samples.dropFirst(8)))
                points = (points + AutoSelection.utility(fresh, goals)) / 2
                let followupTime = fresh.total / Double(fresh.samples.count)
                let drift = followupTime / max(1e-6, (shift ?? 1) * pilot.total / 8) - 1
                penalty += (shift == nil ? 70 : 10) * max(0, drift - 0.10)
                if shift != nil { penalty *= 0.35 }
            }
            scores.append(
                Entry(
                    id: item.job.index, points: points - scale * penalty,
                    hits: result.hits, relativeTime: ratio))
        }
        scores.sort { a, b in
            if a.points != b.points { return a.points > b.points }
            if a.hits != b.hits { return a.hits > b.hits }
            return a.id < b.id
        }
        let changed = run.plan.options.useJointSearch
        let uncertain =
            changed
            && (run.measured.filter { $0.eligible(goals) }.conflicted
                || run.measured.allSatisfy { $0.hits <= control.hits })
        guard limit > 1, stage == .pilot || changed else { return scores.prefix(limit).map(\.id) }
        // Avoid spending every independent probe on near-identical pilot
        // timings. A triangular penalty vanishes 15% of a control time away.
        var kept = [Int]()
        if uncertain && shift == nil && scores.count > limit {
            // Anchor one slot to a conservative speed improvement.
            let goal = 0.84
            let pool = scores.filter { $0.relativeTime < 1 && $0.relativeTime >= 0.42 }
            func bonus(_ e: Entry) -> Double {
                let dist = abs(e.relativeTime - goal)
                return e.points - scale * dist * 42
            }
            if let candidate = pool.max(by: { bonus($0) < bonus($1) }),
                let pos = scores.firstIndex(where: { $0.id == candidate.id }), pos > 0
            {
                let anchor = scores.remove(at: pos)
                let leader = scores.removeFirst()
                kept = [leader.id, anchor.id]
                for i in scores.indices {
                    scores[i].overlap =
                        max(0, 1 - abs(scores[i].relativeTime - anchor.relativeTime) / 0.15)
                        + max(0, 1 - abs(scores[i].relativeTime - leader.relativeTime) / 0.15)
                }
            }
        }
        let emphasis = stage == .pilot ? 1.0 : (uncertain ? 0.5 : 0.35)
        while kept.count < limit,
            let best = scores.indices.max(by: {
                scores[$0].priority(scale * emphasis) < scores[$1].priority(scale * emphasis)
            })
        {
            let winner = scores.remove(at: best)
            kept.append(winner.id)
            for i in scores.indices {
                let distance = abs(scores[i].relativeTime - winner.relativeTime)
                scores[i].overlap += max(0, 1 - distance / 0.15)
            }
        }
        return kept
    }
    /// Reorder whole shortlists only. The cohort is fixed before the next
    /// stage begins. Keeping equal resident profiles together avoids reloads.
    func grouped(_ ids: [Int], after stage: Stage) -> [Int] {
        let entries = run.at(stage)
        let profiles = Dictionary(
            uniqueKeysWithValues: entries.map { ($0.job.index, $0.job.trial.profile.resident) })
        var keys = [Profile]()
        if let last = entries.last { keys.append(last.job.trial.profile.resident) }
        for id in ids {
            if let p = profiles[id], !keys.contains(p) { keys.append(p) }
        }
        return keys.flatMap { p in ids.filter { profiles[$0] == p } }
    }
}

extension Orchestrator {
    // A quiet window by itself is weak evidence of exhaustion. Require
    // observed level coverage and low remaining local variation.
    var credibleStall: Bool {
        guard pilots.count >= domain.limits.depth.patience + 4, run.stableConditions else {
            return false
        }
        let eligible = pilots.map { PilotObservation($0.job.index, $0.result) }.filter {
            $0.eligible(run.plan.goals)
        }
        guard eligible.count >= pilots.count * 3 / 4, untested.isEmpty else { return false }
        let space = domain.space
        let vectors = eligible.map { space.features($0.index) }
        for s in space.segments {
            let points = vectors.filter { $0[0] == s.start }
            guard !points.isEmpty else { return false }
            for (axis, size) in zip(s.axes, s.sizes)
            where domain.limits.permitEdits || axis.costClass != .build {
                guard let k = StudioAxis.allCases.firstIndex(of: axis),
                    Set(points.map { $0[k + 1] }).count >= min(size, 5)
                else { return false }
            }
        }
        let scores = eligible.map { $0.preference(run.plan.goals) }
        let spread = (scores.max() ?? 1) - (scores.min() ?? 0)
        if spread < 0.002 && Set(eligible.map(\.hits)).count == 1 { return true }
        guard pilots.count >= 24, lowReturn,
            let best = eligible.max(by: { $0.preference(run.plan.goals) < $1.preference(run.plan.goals) }
            )
        else { return false }
        let tested = Set(eligible.map(\.index))
        guard space.neighbors(best.index).allSatisfy({ !domain.admits($0) || tested.contains($0) })
        else { return false }
        return domain.options.planner?.checksTiming != true
            || !Predictability.uncertain(eligible, space: space)
    }
}
