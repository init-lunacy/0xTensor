import Foundation

/// A single run owns its build cache and progress. Campaign.next is the sole
/// source of jobs, including when we replay a saved prefix into a new run.
@MainActor struct CampaignRunner {
    let lab: OptimizationLab
    let engine: Engine
    let database: KnowledgeStore
    let inputs: CampaignInputs
    let total: Int
    private var built = BuiltArtifacts()
    private var done = 0

    init(lab: OptimizationLab, engine: Engine, database: KnowledgeStore, inputs: CampaignInputs) {
        self.lab = lab
        self.engine = engine
        self.database = database
        self.inputs = inputs
        total = inputs.plan.options.replyLimit
    }

    mutating func execute(resuming priorRun: Campaign?, publish: (Campaign) -> Void) async throws
        -> CampaignReport
    {
        let plan = inputs.plan
        let previous = try await database.recent(context: plan.context()).first {
            $0.plan.options.protectedRun
        }
        var run: Campaign
        if let priorRun {
            try priorRun.validate(allowPartial: true)
            guard !priorRun.finished, try plan.context() == priorRun.plan.context() else {
                throw AppFailure("Model, device, power or suite changed. Start a fresh search.")
            }
            run = Campaign(plan: plan, prior: priorRun.prior, resumed: true)
        } else {
            run = Campaign(plan: plan, prior: try await database.history(plan))
        }
        try Task.checkCancellation()
        try await database.save(run)
        publish(run)
        let reusable = priorRun?.reusableScreens ?? []
        var cursor = 0
        while let job = try await Self.nextJob(run) {
            try Task.checkCancellation()
            if !job.stage.full && cursor < reusable.count {
                guard reusable[cursor].job == job else {
                    throw AppFailure("Screening order changed.")
                }
                run.rows.append(reusable[cursor])
                cursor += 1
                done += job.stage.replyCount
            } else {
                let row = try await measure(job, in: run)
                run.rows.append(row)
            }
            try await database.save(run)
            publish(run)
        }
        try Task.checkCancellation()
        run.finished = true
        let snapshot = run
        let decision = try await Task.detached { try snapshot.report(previous: previous) }.value
        try Task.checkCancellation()
        try await database.save(run)
        publish(run)
        return decision
    }

    private nonisolated static func nextJob(_ snapshot: Campaign) async throws -> JobSpec? {
        try Task.checkCancellation()
        return try snapshot.next()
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
        let probes = try inputs.probes(for: job)
        let (result, preparation) = try await lab.measureTrial(
            job.trial, probes: probes, passes: job.stage.passes,
            engine: engine, stage: job.stage.rawValue, done: &done, total: total,
            pilotLimit: run.screeningLimit(job.stage).map { .seconds($0) },
            measurePhases: true, buildSeconds: buildSeconds, comparisonBlock: job.block)
        return StudioRow(
            job: job, result: result,
            setupSeconds: max(
                0, ProcessInfo.processInfo.systemUptime - started - result.total),
            thermal: StudioHardware.thermal, power: StudioHardware.power,
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            execution: preparation)
    }
}
