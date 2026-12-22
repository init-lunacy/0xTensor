import Foundation
import Testing
@testable import MaxPlus

private func storageFolder() -> URL {
    URL(filePath: FileManager.default.currentDirectoryPath).appending(path: ".build")
        .appending(path: "TuneStorage-" + UUID().uuidString)
}

func storageRow(_ run: Campaign, job: JobSpec, misses: Set<String> = [],
                seconds: Double = 0.7, peak: Double = 12, first: Double = 0.28) throws -> StudioRow {
    let intent = try #require(run.plan.intent)
    let changed = job.trial != intent.baseline
    let config = try #require(job.trial.profile.deployment)
    var result = TrialResult(trial: job.trial)
    for i in 0..<job.stage.replyCount {
        let pass = i / job.stage.range.count
        let id = job.stage.full ? run.plan.finalIDs[ProbeOrder.index(i, pass: pass, count: 106)] : AdaptiveScreen.ids[i]
        result.samples.append(TrialSample(prompt: id, pass: pass, correct: !(changed && misses.contains(id)),
            seconds: changed ? seconds : 1, firstText: changed ? first : 0.4,
            peakGiB: changed ? peak : 12, decodeRate: 20, thermal: "nominal",
            trace: RequestTrace(policy: job.trial.profile.routing.rawValue, concise: false, effort: job.trial.effort.rawValue),
            visibleSeconds: changed ? first : 0.4))
    }
    let provider = config.backend == .llama
        ? ProviderSettings(provider: "llama.cpp", verification: "native-startup", prefix_cache_policy: "disabled-for-proof", threads: config.threads)
        : ProviderSettings(provider: "mlx-lm", verification: "provider-applied", prefix_cache_policy: "none", prefill_step_size: config.prefill ?? 256)
    return StudioRow(job: job, result: result, setupSeconds: 1, thermal: "nominal", power: "AC", lowPower: false,
        execution: ExecutionCost(build: 0, activation: 0.3, warmup: 0.7, reused: false), provider: provider)
}

@Test func tunePendingDoesNotChangeReplayAndCrashChargesReservation() async throws {
    let folder = storageFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = KnowledgeStore(folder: folder)
    let run = try tuneFixture()
    try await store.save(run)
    let job = try #require(try run.next())
    let pending = try await store.begin(run, job: job, reservedSeconds: 123)
    #expect(pending.spentSeconds == run.spentSeconds)
    #expect(try pending.next() == job)
    let reopened = KnowledgeStore(folder: folder)
    let restored = try await reopened.local(run.id)
    #expect(restored.ledger?.pending?.job == job)
    let resumed = try await reopened.resume(run.id, plan: run.plan)
    #expect(resumed.rows.isEmpty && resumed.resumed)
    #expect(resumed.ledger?.parent == run.id)
    #expect(resumed.spentSeconds == 123)
    #expect(try resumed.next() == job)
    await #expect(throws: (any Error).self) { try await reopened.resume(run.id, plan: run.plan) }
    await #expect(throws: (any Error).self) { try await store.begin(run, job: job, reservedSeconds: 1) }
    let transferred = try await store.local(run.id)
    await #expect(throws: (any Error).self) { try await store.begin(transferred, job: job, reservedSeconds: 1) }
}

@Test func tuneInterruptedPilotsAreRepeatedAndActualCostSurvives() async throws {
    let folder = storageFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = KnowledgeStore(folder: folder)
    var run = try tuneFixture()
    try await store.save(run)
    let first = try #require(try run.next())
    run = try await store.begin(run, job: first, reservedSeconds: 50)
    run = try await store.complete(run, row: storageRow(run, job: first), elapsed: 12)
    #expect(run.spentSeconds == 12)
    let second = try #require(try run.next())
    run = try await store.begin(run, job: second, reservedSeconds: 50)
    run = try await store.interrupt(run, elapsed: 7, reason: "Cancelled")
    #expect(run.spentSeconds == 19)
    let resumed = try await store.resume(run.id, plan: run.plan)
    #expect(resumed.rows.isEmpty)
    #expect(resumed.spentSeconds == 19)
    #expect(try resumed.next() == first)
    #expect(try await store.history(run.plan).isEmpty)
    #expect(try await store.recent().contains { $0.id == resumed.id })
}

@Test func tuneExposureIsDurableBeforeResultAndProfilesRecheckScope() async throws {
    let folder = storageFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = KnowledgeStore(folder: folder)
    var run = try tuneFixture()
    try await store.save(run)
    while let job = try run.next() {
        let before = try await store.exposureCount(run.plan)
        run = try await store.begin(run, job: job, reservedSeconds: 1000)
        #expect(try await store.exposureCount(run.plan) == (job.stage.full ? 1 : before))
        run = try await store.complete(run, row: storageRow(run, job: job), elapsed: 1)
    }
    run.finished = true
    try await store.save(run)
    let winner = try #require(try run.report().winner)
    let reference = try await store.saveProfile(name: "Fast local", run: run.id, trial: winner)
    #expect(try await store.resolveProfile(reference.id, plan: run.plan).trial == winner)
    var changed = run.plan
    changed.options.seed += 1
    await #expect(throws: (any Error).self) { try await store.resolveProfile(reference.id, plan: changed) }
    #expect(try await store.history(run.plan).isEmpty)
    let rows = try await store.discovery(run.plan)
    #expect(rows.allSatisfy { $0.job.stage == .pilot })
    #expect(rows.count == run.at(.pilot).count)
    var reweighted = TunePreferences()
    reweighted.firstText = 50
    let other = try tuneFixture(preferences: reweighted)
    #expect(try await store.discovery(other.plan).count == rows.count)
    #expect(try await store.exposureCount(other.plan) == 1)
    #expect(try await store.finished(run.id).rows.count == run.rows.count)
}

@Test func tuneInterruptedConfirmationRestartsAllMatchedBlocks() async throws {
    let folder = storageFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = KnowledgeStore(folder: folder)
    var run = try tuneFixture()
    try await store.save(run)
    while let job = try run.next(), !job.stage.full {
        run = try await store.begin(run, job: job, reservedSeconds: 100)
        run = try await store.complete(run, row: storageRow(run, job: job), elapsed: 1)
    }
    let opening = try #require(try run.next())
    #expect(opening.stage == .opening)
    run = try await store.begin(run, job: opening, reservedSeconds: 400)
    #expect(try await store.exposureCount(run.plan) == 1)
    let priorSpent = run.spentSeconds
    let resumed = try await store.resume(run.id, plan: run.plan)
    #expect(resumed.spentSeconds == priorSpent + 400)
    #expect(resumed.rows.isEmpty)
    #expect(try resumed.next()?.stage == .pilot)
    #expect(try await store.exposureCount(resumed.plan) == 1)
}

@Test func tuneConcurrentJournalsCannotReplaceAnAdmittedBlock() async throws {
    let folder = storageFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = KnowledgeStore(folder: folder)
    let second = KnowledgeStore(folder: folder)
    let run = try tuneFixture()
    let job = try #require(try run.next())
    try await first.save(run)
    let successes = await withTaskGroup(of: Bool.self) { group in
        for store in [first, second] {
            group.addTask {
                do {
                    _ = try await store.begin(run, job: job, reservedSeconds: 100)
                    return true
                } catch { return false }
            }
        }
        var total = 0
        for await success in group { if success { total += 1 } }
        return total
    }
    #expect(successes == 1)
    #expect(try await first.local(run.id).ledger?.pending?.job == job)
}

@Test func tuneRequiresIndependentLocalReplicationAndChargesRecovery() async throws {
    let folder = storageFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = KnowledgeStore(folder: folder)
    for i in 0...2 {
        var run = try tuneFixture()
        run.ledger = TuneLedger(preflightSeconds: 2, exactPlan: try StudioFiles.fingerprint(run.plan))
        try await store.save(run)
        while let job = try run.next() {
            run = try await store.begin(run, job: job, reservedSeconds: 120)
            run = try await store.complete(run, row: storageRow(run, job: job), elapsed: 0)
        }
        run.finished = true
        let winner = try #require(try run.report().winner)
        let closed = try await store.closeTune(run, restored: i != 0, cleanup: 8)
        #expect(closed.allInSeconds == run.spentSeconds + 8)
        if i == 0 {
            #expect(!closed.finished)
            let resumed = try await store.resume(run.id, plan: run.plan)
            #expect(resumed.spentSeconds == closed.allInSeconds)
        } else {
            #expect(try await store.reproduced(run.id, trial: winner) == (i == 2))
        }
        await #expect(throws: (any Error).self) { try await store.closeTune(run, restored: true, cleanup: 3) }
    }
}
