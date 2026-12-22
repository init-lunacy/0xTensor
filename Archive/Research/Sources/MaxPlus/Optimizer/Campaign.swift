import Foundation

struct DeviceStamp: Codable, Equatable, Sendable {
    let chip, system, engineHash, modelHash: String
    let cores, gpuCores: Int
    let bytes: UInt64
    let lowPower: Bool
    let power: String
    var available: [StudioBackend] = []
    var inventory: ModelInventory?
}
struct CampaignPlan: Codable, Sendable {
    let version: Int
    var options: StudioOptions
    let goals: Experiment
    let device: DeviceStamp
    let bankHash, suiteHash: String
    let finalIDs: [String]
    var toolIDs: [String]?
    var proof: ProfileProof?
    var intent: TuneIntent?
    var isComparison: Bool { proof != nil || intent != nil }
    var reference: Trial? { intent?.baseline ?? proof?.baseline }
    /// Deliberately independent of strategy, seed and pilot budget. Matching
    /// observations inform proposals but can never substitute for a validation.
    func context() throws -> String {
        var canonical = self
        canonical.options.method = .portfolio
        canonical.options.budget = 1
        canonical.options.finalists = 1
        canonical.options.useHistory = true
        canonical.options.protectedRun = true
        canonical.options.seed = 0
        if options.tuning != nil { canonical.options.tuning = SearchLimits() }
        canonical.options.axes = options.supported.filter { options.axes.contains($0) }
        return try StudioFiles.fingerprint(canonical)
    }
    func validate() throws {
        try goals.validate()
        guard (version == 5) == (intent != nil), (version == 4) == (proof != nil) else {
            throw AppFailure("Mismatched optimizer version.")
        }
        if let intent { return try intent.validate(self) }
        if let design {
            let pool = design.pool
            guard try StudioFiles.fingerprint(pool) == bankHash, Set(pool.map(\.id)).count == pool.count,
                Set(pool.map(\.q)).count == pool.count, Set(finalIDs).isDisjoint(with: pool.map(\.id))
            else {
                throw AppFailure("The generated screening bank does not match this campaign.")
            }
        }
        try proof?.validate(self)
        if options.research != nil && version != 3 {
            throw AppFailure("Research requires a protected Studio campaign.")
        }
        if version < 3 && options.planner != nil { throw AppFailure("Invalid planner revision.") }
        if version == 3 || version == 4 {
            try Domain.validate(self)
            if options.protectedRun {
                guard let toolIDs, !toolIDs.isEmpty, Set(toolIDs).count == toolIDs.count,
                    Set(toolIDs).isSubset(of: Set(finalIDs))
                else {
                    throw AppFailure("Missing protected tool subset.")
                }
            }
        }
        guard version == 2 && options.tuning == nil || version == 3 || version == 4, goals.corpus == .combined,
            goals.repetitions == Stage.final.passes, goals.maximumGiB <= 22,
            goals.shortlist == nil, device.bytes > 0, device.cores > 0,
            [bankHash, suiteHash, device.engineHash, device.modelHash].allSatisfy({
                $0.count == 64 && $0.allSatisfy(\.isHexDigit)
            }),
            finalIDs.count == Corpus.combined.count, Set(finalIDs).count == finalIDs.count,
            finalIDs.filter({ $0.hasPrefix("app-") }).count == 14,
            Set(finalIDs).isDisjoint(with: AdaptiveScreen.ids)
        else { throw AppFailure("Inconsistent hardware or validation plan.") }
        _ = try ParameterSpace(options)
    }
}

struct JobSpec: Codable, Equatable, Sendable {
    let stage: Stage
    let index: Int
    let trial: Trial
    var proposal: SearchStep?
    var screen: [String]?
    var block: Int?
}
struct StudioRow: Codable, Sendable {
    let job: JobSpec
    let result: TrialResult
    let setupSeconds: Double
    let thermal, power: String
    let lowPower: Bool
    var execution: ExecutionCost?
    var provider: ProviderSettings?
}
struct Campaign: Codable, Identifiable, Sendable {
    var id = UUID()
    var date = Date()
    let plan: CampaignPlan
    let prior: [PilotObservation]
    var rows = [StudioRow]()
    var finished = false
    var resumed = false
    var ledger: TuneLedger?

    /// Controls always run fresh. A crossover and all subsequent stages are
    /// repeated together so interrupted comparisons never mix two sessions.
    var reusableScreens: [StudioRow] {
        rows.prefix { $0.job.stage != .crossover }.filter { !$0.job.stage.full }
    }

    var stableConditions: Bool {
        rows.allSatisfy { row in
            row.power == plan.device.power && row.lowPower == plan.device.lowPower
                && !["serious", "critical"].contains(row.thermal)
                && !row.result.samples.contains(where: {
                    ["serious", "critical"].contains($0.thermal.lowercased())
                })
        }
    }
    var measured: [PilotObservation] {
        rows.filter { $0.job.stage == .pilot }.map { PilotObservation($0.job.index, $0.result) }
    }
    var seen: Set<Int> { Set((prior + measured).map(\.index)) }
    var frontier: [PilotObservation] {
        PilotObservation.frontier(measured.filter { $0.eligible(plan.goals) }).sorted {
            $0.hits == $1.hits ? $0.seconds < $1.seconds : $0.hits > $1.hits
        }
    }
    func at(_ stage: Stage) -> [StudioRow] { rows.filter { $0.job.stage == stage } }
    func survivors(through stage: Stage, limit: Int, historical: Bool = false) -> [Int] {
        var scored = [TrialResult]()
        let entries = at(stage)
        for row in entries {
            let samples = rows.filter {
                $0.job.index == row.job.index && $0.job.stage != .crossover && !$0.job.stage.full
                    && (historical || $0.job.stage.range.upperBound <= stage.range.upperBound)
            }.flatMap(
                \.result.samples)
            guard !samples.contains(where: { $0.deadline == true }),
                (plan.goals.throughput ?? 0) == 0 || samples.contains(where: { $0.decodeRate != nil })
            else { continue }
            scored.append(TrialResult(trial: row.result.trial, samples: samples))
        }
        let ranked = AdaptiveScreen.ordered(scored, plan: plan.goals, size: stage.range.upperBound)
        return AdaptiveScreen.shortlist(ranked, limit: min(limit, ranked.count)).compactMap { trial in
            entries.first { $0.job.trial == trial }?.job.index
        }
    }

    /// One scheduler drives execution, recovery and independent CLI replay.
    func next() throws -> JobSpec? {
        if let intent = plan.intent { return intent.next(in: self) }
        if plan.version >= 3 { return try Orchestrator(self).next() }
        let opts = plan.options
        let optimizer = try Portfolio(opts, goals: plan.goals, prior: prior)
        let space = optimizer.space
        let n = min(space.count, opts.budget)
        func job(_ stage: Stage, _ index: Int) throws -> JobSpec {
            JobSpec(
                stage: stage, index: index,
                trial: index < 0 ? AutoSelection.baseline : try space.trial(index))
        }
        if opts.protectedRun && rows.isEmpty { return try job(.opening, -1) }
        let pilots = measured
        if pilots.count < n {
            let step = try optimizer.next(pilots)
            var result = try job(.pilot, step.index)
            result.proposal = step
            return result
        }
        let first = survivors(through: .pilot, limit: max(opts.finalists, (n + 1) / 2), historical: true)
        if at(.cut).count < first.count { return try job(.cut, first[at(.cut).count]) }
        let second = survivors(
            through: .cut, limit: max(opts.finalists, (first.count + 1) / 2), historical: true)
        if at(.check).count < second.count { return try job(.check, second[at(.check).count]) }
        guard opts.protectedRun else { return nil }
        if at(.origin).isEmpty { return try job(.origin, 0) }
        let finalists = Array(
            survivors(through: .check, limit: opts.finalists + 1).filter { $0 != 0 }.prefix(
                opts.finalists))
        if at(.final).count < finalists.count { return try job(.final, finalists[at(.final).count]) }
        if at(.closing).isEmpty { return try job(.closing, -1) }
        return nil
    }

    func validate(allowPartial: Bool = false) throws {
        try plan.validate()
        let invalid = AppFailure("Studio evidence is incomplete or cannot be replayed.")
        guard finished || allowPartial, rows.count <= 270 else { throw invalid }
        guard !plan.isComparison || prior.isEmpty else { throw invalid }
        if let intent = plan.intent {
            guard rows.count <= intent.warmups else { throw invalid }
        }
        try validateLedger()
        var replay = Campaign(plan: plan, prior: prior, ledger: ledger)
        replay.ledger?.pending = nil
        for row in rows {
            let stage = row.job.stage
            if plan.version >= 3 { try EvidenceChecks.validate(row) }
            if plan.intent?.isSplash == true { try SplashSample.validate(row, after: replay.rows) }
            if plan.isComparison {
                guard row.provider?.matches(row.job.trial, proof: true) == true,
                    row.execution?.reused == false else { throw invalid }
            }
            guard try replay.next() == row.job, row.result.trial == row.job.trial,
                row.setupSeconds >= 0,
                row.result.samples.count == stage.replyCount
            else { throw invalid }
            for (i, sample) in row.result.samples.enumerated() {
                let pass = i / stage.range.count
                let expected =
                    stage.full
                    ? plan.finalIDs[ProbeOrder.index(i, pass: pass, count: plan.finalIDs.count)]
                    : row.job.screen?[i] ?? AdaptiveScreen.ids[stage.range.lowerBound + i]
                guard sample.prompt == expected, sample.pass == pass, sample.firstText > 0,
                    sample.seconds > 0, sample.peakGiB > 0,
                    sample.visibleSeconds.map({ $0 > 0 && $0 <= sample.seconds + 0.1 }) ?? true,
                    sample.validAcceptance, sample.decodeRate.map({ $0 > 0 }) ?? true,
                    !sample.correct || (sample.emptyAnswer != true && sample.outputLimit != true),
                    sample.deadline != true
                        || (!sample.correct && sample.emptyAnswer == true && sample.trace == nil
                            && sample.seconds >= (replay.screeningLimit(stage) ?? .infinity))
                else { throw invalid }
            }
            replay.rows.append(row)
        }
        if finished, try replay.next() != nil { throw invalid }
    }
}
