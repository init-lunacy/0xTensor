import Foundation
import Testing

@testable import MaxPlus

private func scenario(_ opts: StudioOptions) -> CampaignPlan {
    var goals = Experiment()
    goals.corpus = .combined
    goals.repetitions = 2
    goals.minimumAccuracy = 0
    let id = String(repeating: "a", count: 64)
    let stamp = DeviceStamp(
        chip: "M4", system: "test", engineHash: id, modelHash: id, cores: 10, gpuCores: 10,
        bytes: 24 << 30, lowPower: false, power: "AC", available: opts.backends)
    return CampaignPlan(
        version: 2, options: opts, goals: goals, device: stamp, bankHash: id, suiteHash: id,
        finalIDs: (0..<106).map { ($0 < 14 ? "app-" : "extended-") + String($0) })
}

private func completed(
    _ options: StudioOptions, seconds: Double = 0.8, lose: Bool = false, drift: Bool = false,
    prior: [PilotObservation] = []
) throws -> Campaign {
    var run = Campaign(plan: scenario(options), prior: prior)
    while let job = try run.next() {
        let stage = job.stage
        let duration: Double
        if stage == .final {
            duration = seconds
        } else if stage == .closing && drift {
            duration = 1.5
        } else if stage.full {
            duration = 1
        } else {
            duration = job.index == 1 ? 0.4 : 0.9
        }
        var samples = [TrialSample]()
        for pass in 0..<(stage.full ? 2 : 1) {
            for k in stage.range {
                let id = stage.full ? run.plan.finalIDs[(k + 3 * pass) % 106] : AdaptiveScreen.ids[k]
                let miss = stage == .final && lose && id == "app-0"
                samples.append(
                    TrialSample(
                        prompt: id, pass: pass, correct: !miss, seconds: duration,
                        firstText: duration / 3,
                        peakGiB: 18, decodeRate: 42, thermal: "nominal"))
            }
        }
        run.rows.append(
            StudioRow(
                job: job, result: TrialResult(trial: job.trial, samples: samples),
                setupSeconds: 1, thermal: "nominal", power: "AC", lowPower: false))
    }
    run.finished = true
    return run
}

@Test func registryRestrictsModelCapabilitiesAndEnumeratesUniqueCombinations() throws {
    var options = StudioOptions()
    let full = try ParameterSpace(options)
    #expect(full.count == 179200)
    for segment in full.segments {
        for i in [segment.start, segment.start + 1, segment.start + segment.count - 1] {
            #expect(segment.index(segment.point(i)) == i)
            let p = try full.trial(i).profile
            try p.deployment?.validate(p)
            #expect(p != Profile())
        }
    }
    let asset = ModelAsset(
        id: String(repeating: "1", count: 64), family: "example", gguf: true, splash: true, nvfp4: false,
        recurrent: false)
    options.source = .imported(asset)
    options.backends = StudioBackend.allCases
    #expect(throws: AppFailure.self) { try ParameterSpace(options) } // MLX-LM cannot load GGUF.
    options.backends = [.tuned, .stock, .llama]
    let imported = try ParameterSpace(options)
    #expect(!options.supported.contains(.weights) && !options.supported.contains(.cache))
    let all = try (0..<imported.count).map { try imported.trial($0) }
    #expect(Set(all.map(\.id)).count == imported.count)
    #expect(all.allSatisfy { $0.profile.discovery?.target == nil })
    #expect(all.contains { $0.profile.deployment?.backend == .llama })
    options.source = .installed(.focus)
    #expect(throws: AppFailure.self) { try ParameterSpace(options) }
    #expect(Profile().key == "focus-tuned-int8")
}

@Test func everyMethodReplaysAndNeverRepeatsWithinBudget() throws {
    for method in StudioMethod.allCases {
        var choices = StudioOptions()
        choices.method = method
        choices.budget = 12
        choices.axes = [.routing, .effort, .verification, .gpu]
        let generator = try Portfolio(choices, goals: scenario(choices).goals, prior: [])
        var evidence = [PilotObservation]()
        for _ in 0..<choices.budget {
            let a = try generator.next(evidence)
            let b = try generator.next(evidence)
            #expect(a == b)
            #expect(!evidence.contains { $0.index == a.index })
            var row = TrialResult(trial: try generator.space.trial(a.index))
            row.samples = AdaptiveScreen.ids.prefix(8).map {
                TrialSample(
                    prompt: $0, pass: 0, correct: true, seconds: Double(a.index + 1), firstText: 1,
                    peakGiB: 18, decodeRate: 42, thermal: "nominal")
            }
            evidence.append(PilotObservation(a.index, row))
        }
        #expect(throws: AppFailure.self) { try generator.next(evidence) }
    }
}

@Test func protectedValidationRejectsLossDriftIncompleteAndMixedOrder() throws {
    var opts = StudioOptions()
    opts.backends = [.tuned]
    opts.axes = [.routing]
    opts.budget = 4
    opts.finalists = 1
    let good = try completed(opts)
    let report = try good.report()
    #expect(report.checks.first?.comparisons.count == 3)
    #expect(report.winner?.profile.routing == .finite)
    #expect(report.checks[0].comparisons.allSatisfy { $0.upper < 0 && $0.passes })
    #expect(try completed(opts, lose: true).report().winner == nil)
    #expect(try completed(opts, drift: true).report().winner == nil)
    #expect(try completed(opts, seconds: 0.99).report().winner == nil)
    var broken = good
    broken.rows.removeLast()
    #expect(throws: AppFailure.self) { try broken.validate() }
    broken.finished = false
    try broken.validate(allowPartial: true)
    #expect(try broken.next()?.stage == .closing)
    broken = good
    broken.rows.swapAt(2, 3)
    #expect(throws: AppFailure.self) { try broken.validate() }
    let copy = try JSONDecoder().decode(Campaign.self, from: JSONEncoder().encode(good))
    #expect(try copy.report().winner == report.winner)
    opts.protectedRun = false
    let pilot = try completed(opts)
    #expect(try pilot.report().winner == nil && pilot.at(.opening).isEmpty)
}

@Test func sqliteSealsReportsAndSeparatesDeviceAndObjective() async throws {
    // macOS /var is a symlink. Exercise the same no-follow flags used in Application Support.
    let folder = URL(filePath: FileManager.default.currentDirectoryPath).appending(path: ".build")
        .appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    var o = StudioOptions()
    o.budget = 4
    o.protectedRun = false
    o.axes = [.routing, .gpu]
    let db = KnowledgeStore(folder: folder)
    let run = try completed(o)
    var partial = run
    partial.finished = false
    partial.rows.removeLast()
    try await db.save(partial)
    #expect(try await db.history(run.plan).isEmpty)
    try await db.save(run)
    await #expect(throws: AppFailure.self) { try await db.save(run) }
    let reopened = KnowledgeStore(folder: folder)
    let history = try await reopened.history(run.plan)
    #expect(history.count == 4)
    let fresh = try completed(o, prior: history)
    #expect(fresh.seen.count > run.seen.count)
    #expect(try await reopened.recent().first?.id == run.id)
    o.source = .installed(.m4)
    #expect(try await reopened.history(scenario(o)).isEmpty)
    o.source = .installed(.focus)
    o.axes = [.routing]
    #expect(try await reopened.history(scenario(o)).isEmpty)
}

@Test func extensionCannotInjectLaunchArgumentsOrSkipProtectedValidation() throws {
    let opts = StudioOptions()
    let good = StudioProposal(opts)
    let data = try JSONEncoder().encode(good)
    let reviewed = try StudioProposal.parse(data).reviewed(for: opts.source, available: opts.backends)
    #expect(reviewed.protectedRun)
    var fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    fields["shell"] = "anything"
    #expect(throws: AppFailure.self) {
        try StudioProposal.parse(JSONSerialization.data(withJSONObject: fields))
    }
    #expect(throws: AppFailure.self) {
        try good.reviewed(for: .installed(.m4), available: opts.backends)
    }
    var bad = good
    bad.budget = 999
    #expect(throws: AppFailure.self) { try bad.reviewed(for: opts.source, available: opts.backends) }
}

@Test func powerChangesAndLockedAxesBlockPrematureEscalation() async throws {
    var options = StudioOptions()
    options.backends = [.tuned]
    options.axes = [.routing]
    options.budget = 4
    let previous = try completed(options, seconds: 1.2)
    var unstable = try completed(options, seconds: 1.2)
    let row = unstable.rows[1]
    unstable.rows[1] = StudioRow(
        job: row.job, result: row.result, setupSeconds: 0, thermal: "nominal", power: "Battery",
        lowPower: false)
    let report = try unstable.report(previous: previous)
    #expect(report.unstable && !report.agentReview && report.winner == nil)
    let folder = URL(filePath: FileManager.default.currentDirectoryPath).appending(path: ".build")
        .appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let database = KnowledgeStore(folder: folder)
    try await database.save(unstable)
    #expect(try await database.history(unstable.plan).isEmpty)
    #expect(try await database.recent().count == 1)
    let stable = try completed(options, seconds: 1.2)
    let locked = try stable.report(previous: previous)
    #expect(!locked.agentReview && !locked.outstandingAxes.isEmpty)
}

@Test func recommendationsRequireTwoStableCompleteSearchesWithEveryAxis() throws {
    var o = StudioOptions()
    o.source = .imported(
        ModelAsset(
            id: String(repeating: "f", count: 64), family: "GGUF", gguf: true, splash: false,
            nvfp4: false, recurrent: false))
    o.backends = [.llama]
    o.axes = o.supported
    o.method = .grid
    o.budget = 96
    let previous = try completed(o, seconds: 1.3)
    let latest = try completed(o, seconds: 1.2)
    #expect(try !latest.report().agentReview)
    #expect(try latest.report(previous: previous).agentReview)
    var resumed = latest
    resumed.resumed = true
    #expect(try !resumed.report(previous: previous).agentReview)
    var short = o
    short.budget = 4
    #expect(try !completed(short, seconds: 1.2).report(previous: previous).agentReview)
}

@Test func pairedIntervalsCanVetoAnApparentSpeedWin() throws {
    var o = StudioOptions()
    o.backends = [.tuned]
    o.axes = [.routing]
    o.budget = 4
    o.finalists = 1
    var session = try completed(o)
    let i = try #require(session.rows.firstIndex { $0.job.stage == .final })
    let old = session.rows[i]
    let samples = old.result.samples.map { s in
        TrialSample(
            prompt: s.prompt, pass: s.pass, correct: true, seconds: s.prompt == "app-0" ? 15 : 0.8,
            firstText: 0.3, peakGiB: 18, decodeRate: 42, thermal: "nominal")
    }
    let trial = TrialResult(trial: old.job.trial, samples: samples)
    session.rows[i] = StudioRow(
        job: old.job, result: trial, setupSeconds: 0, thermal: "nominal", power: "AC", lowPower: false)
    let summary = try session.report()
    #expect(trial.total < 0.97 * 212)
    #expect(summary.checks[0].comparisons[0].upper > 0)
    #expect(summary.winner == nil)
}

@Test func modelImportPathAndBackendValidationAreClosed() throws {
    let bad = ModelAsset(
        id: "../bad", family: "Bad", gguf: true, splash: false, nvfp4: false, recurrent: false)
    #expect(!bad.valid)
    var o = StudioOptions()
    o.source = .imported(bad)
    o.backends = [.llama]
    #expect(throws: AppFailure.self) { try ParameterSpace(o) }
    let asset = ModelAsset(
        id: String(repeating: "1", count: 64), family: "GGUF", gguf: true, splash: false, nvfp4: false,
        recurrent: false)
    o.source = .imported(asset)
    let trial = try ParameterSpace(o).trial(0)
    var deployment = try #require(trial.profile.deployment)
    deployment.threads = 128
    #expect(throws: AppFailure.self) { try deployment.validate(trial.profile) }
    var profile = trial.profile
    profile.discovery = DiscoveryRecipe(selector: 25)
    #expect(throws: AppFailure.self) { try trial.profile.deployment?.validate(profile) }
}
