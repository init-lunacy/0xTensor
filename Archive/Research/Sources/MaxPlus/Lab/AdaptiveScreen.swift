import Foundation

/// Successive elimination on independent questions. Only the held-out suite can promote a profile.
enum AdaptiveScreen {
    static let firstCount = 8
    static let extraCount = 12
    static let count = firstCount + extraCount
    static let ids: [String] = (1...count).map { String(format: "screen1-%02d", $0) }

    static func capacity(_ n: Int) -> Int { min(n, 16, (n + 1) / 2 + 2) }

    static func ordered(_ rows: [TrialResult], plan: Experiment, size: Int) -> [TrialResult] {
        rows.filter {
            $0.samples.count == size && $0.peak > 0 && $0.peak <= Double(plan.maximumGiB)
        }.sorted { a, b in
            if a.hits != b.hits { return a.hits > b.hits }
            let x = AutoSelection.utility(a, plan)
            let y = AutoSelection.utility(b, plan)
            return x != y ? x > y : a.id < b.id
        }
    }

    /// Keep the leading third, expanding the cut for ties. Give a fast near-leader
    /// one slot, but never displace the accuracy leader.
    static func next(_ rows: [TrialResult], plan: Experiment, limit: Int) -> [Trial] {
        let sorted = ordered(rows, plan: plan, size: firstCount)
        let n = sorted.count
        guard n > limit else { return sorted.map(\.trial) }
        var k = min(n, max(limit + 1, (n + 2) / 3))
        while k < capacity(n) && sorted[k].hits == sorted[k - 1].hits { k += 1 }
        return shortlist(sorted, limit: k)
    }

    static func shortlist(_ sorted: [TrialResult], limit: Int) -> [Trial] {
        var best = Array(sorted.prefix(limit))
        if limit > 1, let top = best.first,
            let fast = sorted.filter({
                $0.hits >= top.hits - 1 && !$0.samples.contains(where: { $0.deadline == true })
            }).min(by: {
                $0.total == $1.total ? $0.id < $1.id : $0.total < $1.total
            }), !best.contains(where: { $0.id == fast.id })
        {
            best[best.count - 1] = fast
        }
        return best.map(\.trial)
    }

    static func combined(_ pilots: [TrialResult], _ followup: [TrialResult]) -> [TrialResult] {
        followup.compactMap { extra in
            guard let initial = pilots.first(where: { $0.trial == extra.trial }) else { return nil }
            return TrialResult(trial: initial.trial, samples: initial.samples + extra.samples)
        }
    }

    static func finalists(
        _ first: [TrialResult], _ second: [TrialResult], plan: Experiment,
        limit: Int
    ) -> [Trial] {
        shortlist(ordered(combined(first, second), plan: plan, size: count), limit: limit)
    }
}

extension AutoEvidence {
    func validateRounds(plan: Experiment, finalIDs: Set<String>) throws -> [Trial] {
        let invalid = AppFailure("Adaptive screening records do not match the measured rounds.")
        let expected = AdaptiveScreen.next(pilots, plan: plan, limit: options.finalists)
        let ids = AdaptiveScreen.ids
        guard let followup, !followup.isEmpty, Set(ids).isDisjoint(with: finalIDs),
            pilots.allSatisfy({
                $0.samples.map(\.prompt) == Array(ids.prefix(AdaptiveScreen.firstCount))
            }),
            followup.map(\.trial) == expected,
            followup.allSatisfy({ row in
                row.samples.map(\.prompt) == Array(ids.suffix(AdaptiveScreen.extraCount))
                    && row.samples.allSatisfy {
                        $0.deadline != true && $0.validAcceptance
                            && ($0.emptyAnswer != true || !$0.correct) && $0.pass == 0
                            && $0.seconds > 0
                            && $0.firstText > 0
                            && $0.peakGiB > 0 && ($0.decodeRate.map { $0 > 0 } ?? true)
                    }
            })
        else { throw invalid }
        let available = Set(pilots.map { $0.trial.profile.weights })
        guard
            options.depth == .discovery
                || options.candidates(available: available) == pilots.map(\.trial),
            inventory == nil || inventory == pilots.map(\.trial)
        else { throw invalid }
        return AdaptiveScreen.finalists(pilots, followup, plan: plan, limit: options.finalists)
    }
}

extension Measurement {
    /// Resume whole screening rows only. Never carry over a control, final score or winner.
    func screeningPrefix(
        matching fresh: Measurement, options: AutoOptions,
        candidates: [Trial], hash: String
    ) throws -> [TrialResult] {
        let invalid = AppFailure("The saved screening and current grid differ. Start a new run.")
        var old = plan
        old.shortlist = fresh.plan.shortlist
        guard !finished, old == fresh.plan, suiteSHA256 == fresh.suiteSHA256,
            ramBytes == fresh.ramBytes, system == fresh.system,
            let evidence = automatic, evidence.options == options, options.adaptive == true,
            options.recheck == true, evidence.closingControl == nil, evidence.pilotSHA256 == hash,
            !evidence.pilots.isEmpty
        else { throw invalid }
        if options.depth == .discovery {
            guard candidates == Discovery.starting(options.searchVersion ?? 2).map(\.trial) else {
                throw invalid
            }
            try Discovery.verify(evidence, plan: old, complete: !(evidence.followup ?? []).isEmpty)
        } else {
            guard evidence.inventory == candidates,
                candidates.starts(with: evidence.pilots.map(\.trial))
            else { throw invalid }
        }
        let extra = evidence.followup ?? []
        if !extra.isEmpty {
            let survivors = AdaptiveScreen.next(evidence.pilots, plan: old, limit: options.finalists)
            guard evidence.pilots.count == candidates.count + options.steps,
                survivors.starts(with: extra.map(\.trial))
            else { throw invalid }
        }
        func check(_ rows: [TrialResult], _ ids: [String]) throws {
            for row in rows {
                guard row.samples.map(\.prompt) == ids,
                    row.samples.allSatisfy({
                        $0.pass == 0 && $0.peakGiB > 0 && $0.seconds > 0 && $0.firstText > 0
                            && ($0.decodeRate.map { $0 > 0 } ?? true)
                            && $0.validAcceptance && ($0.emptyAnswer != true || !$0.correct)
                    })
                else { throw invalid }
            }
        }
        try check(evidence.pilots, Array(AdaptiveScreen.ids.prefix(AdaptiveScreen.firstCount)))
        guard !extra.flatMap(\.samples).contains(where: { $0.deadline == true }) else { throw invalid }
        try check(extra, Array(AdaptiveScreen.ids.suffix(AdaptiveScreen.extraCount)))
        return evidence.pilots
    }
}
