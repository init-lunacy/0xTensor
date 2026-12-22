import Foundation

extension OptimizationLab {
    func race(
        goals: Experiment, options: AutoOptions, candidates: [Trial], engine: Engine,
        baseline: Measurement?, continuing previous: Measurement?
    ) async throws {
        let discovering = options.depth == .discovery
        let version = options.searchVersion ?? 0
        if discovering {
            guard baseline == nil, (1...2).contains(version) else {
                throw AppFailure("Discovery requires fresh controls and a supported search policy.")
            }
            try ModelBuilder.checkDiscoveryInputs(engine.root)
        }
        guard !engine.online || engine.owns else {
            throw AppFailure(
                "Auto Tune needs to switch profiles. Stop the separate web launcher and start the engine from this app first."
            )
        }
        guard !candidates.isEmpty, (1...3).contains(options.finalists),
            let url = Bundle.main.url(
                forResource: options.adaptive == true ? "screening" : "pilot", withExtension: "json")
        else { throw AppFailure("No compatible pilot candidates or fixtures.") }
        let bank = try JSONDecoder().decode([Probe].self, from: Data(contentsOf: url))
        let combined = try Corpus.combined.load()
        let pilots = Array(bank.prefix(AdaptiveScreen.firstCount))
        let all = bank + combined
        guard options.adaptive == true ? bank.map(\.id) == AdaptiveScreen.ids : bank.count == 8,
            Set(all.map(\.q)).count == all.count, Set(all.map(\.id)).count == all.count
        else {
            throw AppFailure("Pilot prompts must be separate from the final test.")
        }
        var intent = goals
        intent.shortlist = [AutoSelection.baseline]
        try intent.validate()
        let path = try archive.newRun()
        let pilotHash = try Measurement(plan: intent, probes: bank).suiteSHA256
        var screened = [TrialResult]()
        var done = 0
        let passes = intent.repetitions
        var total = options.requestCount(candidates.count)
        var initial = try Measurement(plan: intent, probes: combined)
        if let previous {
            guard baseline == nil else { throw AppFailure("A continuation needs fresh controls.") }
            screened = try previous.screeningPrefix(
                matching: initial, options: options,
                candidates: candidates, hash: pilotHash)
        }
        if let baseline {
            try baseline.validateReplay()
            guard baseline.suiteSHA256 == initial.suiteSHA256, baseline.ramBytes == initial.ramBytes,
                baseline.system == initial.system,
                baseline.plan.repetitions == passes,
                baseline.results.map(\.trial) == [AutoSelection.baseline],
                baseline.results.first?.samples.map(\.prompt) == combined.map(\.id),
                abs(baseline.date.timeIntervalSinceNow) < 3600
            else { throw AppFailure("Baseline provenance mismatch.") }
            initial.results = baseline.results
            done = combined.count
        } else {
            initial.results = [
                try await evaluate(
                    AutoSelection.baseline, probes: combined, passes: passes, engine: engine,
                    stage: "Baseline", done: &done, total: total)
            ]
        }
        let source = previous?.automatic?.screeningSource ?? previous?.date
        initial.automatic = AutoEvidence(
            options: options, pilotSHA256: pilotHash, pilots: screened,
            reusedBaseline: baseline?.date, followup: previous?.automatic?.followup,
            screeningSource: source,
            inventory: discovering ? Discovery.inventory(screened, version: version) : candidates)
        done += screened.count * AdaptiveScreen.firstCount
        try checkpoint(initial, at: path)
        live.screen(screened.map(\.id))
        let count = candidates.count + options.steps
        var built = BuiltArtifacts()
        while screened.count < count {
            try Task.checkCancellation()
            let candidate =
                discovering
                ? try Discovery.next(screened, plan: goals, version: version).trial
                : candidates[screened.count]
            if let recipe = built.remaining(candidate.profile.discovery) {
                updateStatus("Preparing " + candidate.label)
                try await engine.drain()
                try await calibrate(.focus, root: engine.root, recipe: recipe)
                built.record(recipe)
            }
            let weight = candidate.profile.weights
            if weight.custom && !weight.available(engine.root) {
                guard options.buildNew else { throw AppFailure("Weight build was not enabled.") }
                try await engine.drain()
                try await calibrate(weight, root: engine.root)
            }
            let row = try await evaluate(
                candidate, probes: pilots, passes: 1, engine: engine,
                stage: screened.count < candidates.count
                    ? "Pilot" : "Refinement \(screened.count - candidates.count + 1)", done: &done,
                total: total,
                pilotLimit: discovering && version == 2 ? .seconds(PilotDeadline.seconds) : nil)
            screened.append(row)
            live.screen(screened.map(\.id))
            initial.automatic?.pilots = screened
            if discovering {
                initial.automatic?.inventory = Discovery.inventory(screened, version: version)
            }
            try checkpoint(initial, at: path)
        }
        let selected: [Trial]
        if options.adaptive == true {
            let survivors = AdaptiveScreen.next(screened, plan: goals, limit: options.finalists)
            total -=
                (AdaptiveScreen.capacity(count) - survivors.count) * AdaptiveScreen.extraCount
            live.screen(screened.map(\.id), keeping: survivors.map(\.id))
            let extra = Array(bank.dropFirst(AdaptiveScreen.firstCount))
            var followup = initial.automatic?.followup ?? []
            done += followup.count * AdaptiveScreen.extraCount
            for candidate in survivors.dropFirst(followup.count) {
                try Task.checkCancellation()
                let row = try await evaluate(
                    candidate, probes: extra, passes: 1, engine: engine, stage: "Round 2",
                    done: &done, total: total)
                followup.append(row)
                initial.automatic?.followup = followup
                try checkpoint(initial, at: path)
            }
            selected = AdaptiveScreen.finalists(
                screened, followup, plan: goals, limit: options.finalists)
        } else {
            selected = AutoSelection.finalists(screened, goals: goals, limit: options.finalists)
        }
        guard !selected.isEmpty else {
            throw AppFailure("All pilot candidates exceeded the memory limit.")
        }
        total = done + (selected.count + (options.recheck == true ? 1 : 0)) * passes * combined.count
        live.screen(screened.map(\.id), keeping: selected.map(\.id))
        intent.shortlist = [AutoSelection.baseline] + selected
        try intent.validate()
        var final = try Measurement(plan: intent, probes: combined)
        final.automatic = initial.automatic
        final.results = initial.results
        try checkpoint(final, at: path)
        for finalist in selected {
            let result = try await evaluate(
                finalist, probes: combined, passes: passes, engine: engine, stage: "Final", done: &done,
                total: total)
            final.results.append(result)
            try checkpoint(final, at: path)
        }
        if options.recheck == true {
            let last = try await evaluate(
                AutoSelection.baseline, probes: combined, passes: passes, engine: engine,
                stage: "Recheck", done: &done, total: total)
            final.automatic?.closingControl = last
        }
        try Task.checkCancellation()
        final.finished = true
        try final.validateReplay()
        try checkpoint(final, at: path)
        updateStatus(
            final.winner.map {
                $0.trial == AutoSelection.baseline ? "Keep Max Plus Auto" : "Selected " + $0.trial.label
            } ?? "No qualifying winner")
    }
}
