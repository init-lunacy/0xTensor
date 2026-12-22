import Foundation

/// A single run owns its build cache and progress. Campaign.next is the sole
/// source of jobs, including when we replay a saved prefix into a new run.
@MainActor struct CampaignRunner {
    let lab: OptimizationLab
    let engine: Engine
    let database: KnowledgeStore
    let inputs: CampaignInputs
    let total: Int
    var preflightStarted: Double?
    private var built = BuiltArtifacts()
    private var done = 0

    init(lab: OptimizationLab, engine: Engine, database: KnowledgeStore, inputs: CampaignInputs) {
        self.lab = lab
        self.engine = engine
        self.database = database
        self.inputs = inputs
        total = inputs.plan.intent?.replyLimit ?? inputs.plan.proof?.replyLimit ?? inputs.plan.options.replyLimit
    }

    mutating func execute(resuming priorRun: Campaign?, publish: (Campaign) -> Void) async throws
        -> CampaignReport
    {
        let plan = inputs.plan
        let history = try await database.recent(context: plan.context())
        let previous = history.first {
            $0.plan.options.protectedRun
        }
        var run: Campaign
        if let priorRun {
            try priorRun.validate(allowPartial: true)
            guard !priorRun.finished, try StudioFiles.fingerprint(plan) == StudioFiles.fingerprint(priorRun.plan) else {
                throw AppFailure("Model, device, power or suite changed. Start a fresh search.")
            }
            if plan.version == 5 {
                run = try await database.resume(priorRun.id, plan: plan)
            } else {
                run = Campaign(plan: plan, prior: priorRun.prior, resumed: true)
            }
        } else {
            run = Campaign(plan: plan, prior: try await database.history(plan))
        }
        if plan.intent != nil, let preflightStarted {
            var ledger = run.ledger ?? TuneLedger()
            ledger.exactPlan = try StudioFiles.fingerprint(plan)
            ledger.preflightSeconds = ProcessInfo.processInfo.systemUptime - preflightStarted
            run.ledger = ledger
        }
        try Task.checkCancellation()
        try await database.save(run)
        publish(run)
        let reusable = plan.version == 5 ? [] : (priorRun?.reusableScreens ?? [])
        var cursor = 0
        while let job = try await Self.nextJob(run) {
            try Task.checkCancellation()
            lab.live.observe(run, next: job.stage)
            if !job.stage.full && cursor < reusable.count {
                guard reusable[cursor].job == job else {
                    throw AppFailure("Screening order changed.")
                }
                run.rows.append(reusable[cursor])
                cursor += 1
                done += job.stage.replyCount
            } else {
                if plan.version == 5 {
                    let remaining = plan.intent.map { Double($0.preferences.minutes) * 60 - run.spentSeconds }
                    let deadline = plan.intent?.preferences.minutes == 0 ? nil : remaining
                    let reservation = deadline ?? Double(120 + job.stage.replyCount * 120)
                    run = try await database.begin(run, job: job, reservedSeconds: reservation)
                    publish(run)
                    let started = ProcessInfo.processInfo.systemUptime
                    do {
                        let row = try await measureBounded(job, in: run, seconds: deadline)
                        run = try await database.complete(run, row: row,
                            elapsed: ProcessInfo.processInfo.systemUptime - started)
                    } catch {
                        // The transaction is intentionally awaited even on cancellation.
                        // Engine restoration belongs to the outer lab operation and is
                        // never subject to this measurement deadline.
                        run = try await database.interrupt(run,
                            elapsed: ProcessInfo.processInfo.systemUptime - started,
                            reason: error is CancellationError ? "Cancelled or deadline reached" : "Block failed")
                        publish(run)
                        throw error
                    }
                } else {
                    let row = try await measure(job, in: run)
                    run.rows.append(row)
                }
            }
            if plan.version != 5 { try await database.save(run) }
            publish(run)
        }
        try Task.checkCancellation()
        run.finished = true
        let snapshot = run
        let decision = try await Task.detached { try snapshot.report(previous: previous) }.value
        try Task.checkCancellation()
        if plan.intent == nil { try await database.save(run) }
        publish(run)
        if !plan.isComparison, let winner = decision.winner,
           let row = run.at(.final).first(where: { $0.result.trial == winner }) {
            let prior = history.filter { $0.plan.options.protectedRun && $0.stableConditions }
                .flatMap { $0.at(.final) }.compactMap { $0.result.score(plan.goals) }
            lab.live.record(row.result.id, score: row.result.score(plan.goals), prior: prior)
        }
        return decision
    }

    private nonisolated static func nextJob(_ snapshot: Campaign) async throws -> JobSpec? {
        try Task.checkCancellation()
        return try snapshot.next()
    }

    private mutating func measureBounded(_ job: JobSpec, in run: Campaign, seconds: Double?) async throws -> StudioRow {
        guard let seconds else { return try await measure(job, in: run) }
        guard seconds > 0 else { throw AppFailure("Tuning budget reached.") }
        var worker = self
        let measurement = Task { @MainActor in
            let row = try await worker.measure(job, in: run)
            return (row, worker)
        }
        let deadline = Task { @MainActor in
            try await Task.sleep(for: .seconds(seconds))
            measurement.cancel()
        }
        defer { deadline.cancel() }
        let (row, updated) = try await withTaskCancellationHandler {
            try await measurement.value
        } onCancel: {
            measurement.cancel()
        }
        self = updated
        return row
    }

    private mutating func measure(_ job: JobSpec, in run: Campaign) async throws -> StudioRow {
        let started = ProcessInfo.processInfo.systemUptime
        var buildSeconds = 0.0
        if let recipe = built.remaining(job.trial.profile.discovery) {
            try await engine.drain()
            try await lab.calibrate(.focus, root: engine.root, recipe: recipe)
            built.record(recipe)
            buildSeconds = ProcessInfo.processInfo.systemUptime - started
        }
        let proof = run.plan.isComparison
        if proof { try StudioHardware.requireHeadroom() }
        let probes = try inputs.probes(for: job)
        let (result, preparation) = try await lab.measureTrial(
            job.trial, probes: probes, passes: job.stage.passes,
            engine: engine, stage: proof && [.opening, .closing].contains(job.stage) ? "Current profile" : job.stage.rawValue, done: &done, total: total,
            pilotLimit: run.screeningLimit(job.stage).map { .seconds($0) },
            measurePhases: true, buildSeconds: buildSeconds, comparisonBlock: job.block, proof: proof, limitGiB: run.plan.goals.maximumGiB)
        let provider = proof ? try await EngineStats.read().effectiveProvider : nil
        if proof && provider?.matches(job.trial, proof: true) != true { throw AppFailure("Provider changed during comparison.") }
        return StudioRow(
            job: job, result: result,
            setupSeconds: max(
                0, ProcessInfo.processInfo.systemUptime - started - result.total),
            thermal: StudioHardware.thermal, power: StudioHardware.power,
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            execution: preparation, provider: provider)
    }
}
