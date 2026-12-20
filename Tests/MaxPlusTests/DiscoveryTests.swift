import Foundation
import Testing

@testable import MaxPlus

private func pilots(
    _ trial: Trial, ids: [String] = Array(AdaptiveScreen.ids.prefix(8)),
    miss: String? = nil, delay: Double = 1, acceptance: Double = 0.5
) -> TrialResult {
    TrialResult(
        trial: trial,
        samples: ids.map {
            TrialSample(
                prompt: $0, pass: 0, correct: $0 != miss, seconds: delay, firstText: 0.25,
                peakGiB: 19, decodeRate: 50, thermal: "nominal", draftAcceptance: acceptance)
        })
}

private func searchPlan() -> Experiment {
    var plan = Experiment()
    plan.corpus = .combined
    plan.repetitions = 2
    plan.minimumAccuracy = 0
    plan.shortlist = [AutoSelection.baseline]
    return plan
}

private func search(_ count: Int, miss: String? = nil) throws -> [TrialResult] {
    var rows = [TrialResult]()
    for _ in 0..<count {
        let proposal = try Discovery.next(rows, plan: searchPlan())
        rows.append(pilots(proposal.trial, miss: miss))
    }
    return rows
}

@Test func discoveryIsBoundedNovelAndSensitiveToMeasuredOutcomes() throws {
    let options = AutoOptions(depth: .discovery, iterations: 90).protected
    let n = Discovery.seeds.count
    #expect(options.steps == 6)
    #expect(
        options.adaptive == true && options.repeatFinal && options.recheck == true
            && options.protectRegression == true)
    #expect(options.requestCount(n) == (n + 6) * 8 + AdaptiveScreen.capacity(n + 6) * 12 + 4 * 212)
    let success = try search(n + 6)
    let misses = try search(n + 6, miss: "screen1-04")
    #expect(success[n].trial != misses[n].trial)
    #expect(success[n].trial.profile.discovery?.target != nil)
    #expect(success[n].trial.profile.discovery?.target?.strength == 85)
    // Tied pilots use the stable trial ID. Attention sorts first and has 22 projections.
    #expect(
        success[n].trial.profile.discovery?.target
            == ProjectionMix(high: 9, strength: 85, family: .attention))
    #expect(
        misses[n].trial.profile.discovery?.target
            == ProjectionMix(high: 13, strength: 85, family: .attention))
    #expect(Set(success.map(\.id)).count == n + 6)
    #expect(Set(misses.map(\.id)).count == n + 6)
    #expect(success.map(\.trial).allSatisfy { $0 != AutoSelection.baseline })
    #expect(success.allSatisfy { $0.trial.profile.discovery?.valid ?? true })
    #expect(try search(n + 6).map(\.id) == success.map(\.id))
    var lowMemory = searchPlan()
    lowMemory.maximumGiB = 16
    #expect(throws: AppFailure.self) { try Discovery.next(Array(success.prefix(n)), plan: lowMemory) }
}

@Test func selectorAndHardwareRespondToMeasurements() throws {
    var rows = try search(Discovery.starting(1).count)
    for i in rows.indices {
        let t = rows[i].trial
        if t.profile.discovery?.selector == -50 {
            rows[i] = pilots(t, acceptance: 0.95)
        } else if t.profile.compactKV {
            rows[i] = pilots(t, delay: 0.5)
        }
    }
    let next = try Discovery.next(rows, plan: searchPlan(), version: 1)
    #expect(next.trial.profile.compactKV)
    #expect(next.trial.profile.discovery?.selector == -50)
    let second = try Discovery.next(rows + [pilots(next.trial)], plan: searchPlan(), version: 1)
    #expect(second.trial.profile.discovery?.selector == -75)
}

@Test func discoveryResumesOnlyValidatedPrefixesAndReplaysProtectedFinals() throws {
    var plan = searchPlan()
    let options = AutoOptions(depth: .discovery, finalists: 1).protected
    let seeds = Discovery.seeds.map(\.trial)
    let rows = try search(seeds.count + options.steps)
    let prefix = Array(rows.dropLast())
    let hash = String(repeating: "a", count: 64)
    var saved = try MaxPlus.Measurement(plan: plan, probes: [])
    saved.automatic = AutoEvidence(
        options: options, pilotSHA256: hash, pilots: prefix,
        reusedBaseline: nil, inventory: Discovery.inventory(prefix))
    let fresh = try MaxPlus.Measurement(plan: plan, probes: [])
    let resumed = try saved.screeningPrefix(
        matching: fresh, options: options, candidates: seeds, hash: hash)
    #expect(try Discovery.next(resumed, plan: plan).trial == rows.last?.trial)
    saved.automatic?.pilots.swapAt(0, 1)
    #expect(throws: AppFailure.self) {
        try saved.screeningPrefix(matching: fresh, options: options, candidates: seeds, hash: hash)
    }
    let follow = AdaptiveScreen.next(rows, plan: plan, limit: 1).map {
        pilots($0, ids: Array(AdaptiveScreen.ids.suffix(12)))
    }
    let finalists = AdaptiveScreen.finalists(rows, follow, plan: plan, limit: 1)
    plan.shortlist = [AutoSelection.baseline] + finalists
    var run = try MaxPlus.Measurement(plan: plan, probes: [])
    func final(_ trial: Trial, _ seconds: Double) -> TrialResult {
        var result = TrialResult(trial: trial)
        for pass in 0..<2 {
            for index in 0..<106 {
                let i = (index + pass * 3) % 106
                result.samples.append(
                    TrialSample(
                        prompt: (i < 14 ? "app-" : "more-") + String(i), pass: pass,
                        correct: i != 24, seconds: seconds, firstText: 0.4, peakGiB: 19, decodeRate: 50,
                        thermal: "nominal"))
            }
        }
        return result
    }
    let control = final(AutoSelection.baseline, 1)
    run.automatic = AutoEvidence(
        options: options, pilotSHA256: hash, pilots: rows, reusedBaseline: nil,
        closingControl: control, followup: follow, inventory: Discovery.inventory(rows))
    run.results = [control, final(finalists[0], 0.8)]
    run.finished = true
    let replay = try JSONDecoder().decode(MaxPlus.Measurement.self, from: JSONEncoder().encode(run))
    try replay.validateReplay()
    #expect(replay.winner?.trial == finalists[0])
    let review = try SearchReview(#require(replay.automatic), plan: replay.plan)
    #expect(review.plateau && review.steps.count == 3)
    #expect(review.findings.isEmpty)
    #expect(!replay.agentReview(in: [replay]))
    var changed = replay
    changed.results[1].samples[209] = TrialSample(
        prompt: "app-0", pass: 1, correct: false, seconds: 0.8, firstText: 0.4,
        peakGiB: 19, decodeRate: 50, thermal: "nominal")
    changed.results[1].samples[127] = TrialSample(
        prompt: "more-24", pass: 1, correct: true, seconds: 0.8, firstText: 0.4,
        peakGiB: 19, decodeRate: 50, thermal: "nominal")
    try changed.validateReplay()
    #expect(changed.winner?.trial == AutoSelection.baseline)
    let old = try earlierRun(changed)
    #expect(changed.agentReview(in: [old]))
    #expect(!changed.agentReview(in: [changed]))
    var partial = old
    partial.finished = false
    #expect(!changed.agentReview(in: [partial]))
    var resumedOld = old
    resumedOld.automatic?.screeningSource = old.date
    #expect(!changed.agentReview(in: [resumedOld]))
    changed = replay
    changed.results[1].samples.swapAt(106, 107)
    #expect(throws: AppFailure.self) { try changed.validateReplay() }
    changed = replay
    changed.automatic?.closingControl = nil
    #expect(throws: AppFailure.self) { try changed.validateReplay() }
    changed = replay
    changed.automatic?.pilots[0].samples[0].draftAcceptance = 2
    #expect(throws: AppFailure.self) { try changed.validateReplay() }
    changed = replay
    changed.automatic?.pilots[seeds.count] = pilots(AutoSelection.baseline)
    #expect(throws: AppFailure.self) { try changed.validateReplay() }
}

@Test func discoveryRejectsInvalidRecipesAndKeepsLegacyKeys() throws {
    #expect(!DiscoveryRecipe(selector: 101).valid)
    #expect(!DiscoveryRecipe(gpu: 10).valid)
    #expect(!ProjectionMix(high: 22, strength: 90, family: .attention).valid)
    #expect(Profile().key == "focus-tuned-int8")
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    #expect(throws: (any Error).self) { try DiscoveryRecipe(selector: 50).verify(in: root) }
}

/// Opt in after materializing the smoke-test pair on this Mac. Reads files only.
@Test(.enabled(if: ProcessInfo.processInfo.environment["MAXPLUS_DISCOVERY_ROOT"] != nil))
@MainActor func verifyInstalledDiscoveryInputs() throws {
    let path = try #require(ProcessInfo.processInfo.environment["MAXPLUS_DISCOVERY_ROOT"])
    try ModelBuilder.checkDiscoveryInputs(URL(filePath: path))
    let storage = ProcessInfo.processInfo.environment["TENSOR_CANDIDATE_STORAGE"]
        .map { URL(filePath: $0).resolvingSymlinksInPath() } ?? DiscoveryRecipe.storage
    try DiscoveryRecipe(target: .init(high: 22, strength: 85, family: .all), selector: 50)
        .verify(in: storage)
}

private func earlierRun(_ run: MaxPlus.Measurement) throws -> MaxPlus.Measurement {
    var raw = try #require(
        JSONSerialization.jsonObject(with: JSONEncoder().encode(run)) as? [String: Any])
    raw["date"] = run.date.addingTimeInterval(-7200).timeIntervalSinceReferenceDate
    var earlier = try JSONDecoder().decode(
        MaxPlus.Measurement.self, from: JSONSerialization.data(withJSONObject: raw))
    earlier.results[0].samples[0] = TrialSample(
        prompt: "app-0", pass: 0, correct: true, seconds: 0.97, firstText: 0.4, peakGiB: 19,
        decodeRate: 50, thermal: "nominal")
    try earlier.validateReplay()
    return earlier
}

@Test func feedbackTransfersOneSettingWithoutChasingAcceptance() throws {
    var rows = try search(Discovery.seeds.count, miss: "screen1-02")
    for i in rows.indices {
        let trial = rows[i].trial
        if trial.profile.routing == .finite { rows[i] = pilots(trial, delay: 0.85) }
        if trial.profile.compactKV { rows[i] = pilots(trial, miss: "screen1-02", delay: 0.75) }
        if trial.profile.discovery?.selector == 50 {
            rows[i] = pilots(trial, miss: "screen1-02", delay: 3, acceptance: 0.99)
        }
    }
    let proposal = try Discovery.next(rows, plan: searchPlan())
    let parent = try #require(proposal.parent)
    #expect(parent.profile.routing == .finite)
    var expected = parent.profile
    expected.compactKV = true
    #expect(proposal.trial.profile == expected)
    let child = pilots(proposal.trial, miss: "screen1-03", delay: 3, acceptance: 0.99)
    let change = PilotChange(child, pilots(parent, miss: "screen1-02"))
    #expect(change.recovered == ["screen1-02"] && change.lost == ["screen1-03"])
    #expect(!change.improved)
    let next = try Discovery.next(rows + [child], plan: searchPlan())
    #expect(next.parent != child.trial && next.trial != child.trial)
}

@Test func partialBuildReuseIsScopedToVerifiedArtifacts() {
    let mix = ProjectionMix(high: 15, strength: 70, family: .all)
    var built = BuiltArtifacts()
    let target = DiscoveryRecipe(target: mix)
    let combined = DiscoveryRecipe(target: mix, selector: 25)
    #expect(built.remaining(combined) == combined)
    built.record(target)
    #expect(built.remaining(combined) == DiscoveryRecipe(selector: 25))
    built.record(DiscoveryRecipe(selector: 25))
    #expect(built.remaining(combined) == nil)
    #expect(BuiltArtifacts().remaining(combined) == combined)
}

@Test func onlyTheDeadlineCanConvertWorkToAMiss() async throws {
    let slow = try await PilotDeadline.run(limit: .milliseconds(15)) {
        try await Task.sleep(for: .seconds(5))
        return 9
    }
    #expect(slow == nil)
    #expect(try await PilotDeadline.run { 7 } == 7)
    await #expect(throws: AppFailure.self) {
        try await PilotDeadline.run { () -> Int in throw AppFailure("transport") }
    }
    let job = Task {
        try await PilotDeadline.run {
            try await Task.sleep(for: .seconds(1))
            return 1
        }
    }
    job.cancel()
    await #expect(throws: CancellationError.self) { try await job.value }
}

@Test func retrySuggestionsRequireRepeatFailuresAndNeverDuplicateTimedOutProfiles() throws {
    var rows = try search(Discovery.seeds.count, miss: "screen1-01")
    let i = try #require(rows.firstIndex { $0.trial.profile.routing == .finite })
    rows[i].samples[0].toolRetries = 2
    #expect(FeedbackSearch.repair(rows) == nil)
    rows[i].samples[1] = TrialSample(
        prompt: "screen1-02", pass: 0, correct: false, seconds: 2, firstText: 2, peakGiB: 19,
        decodeRate: nil, thermal: "nominal", toolRetries: 1)
    let proposed = try Discovery.next(rows, plan: searchPlan())
    #expect(proposed.parent == rows[i].trial)
    #expect(proposed.trial.profile.routing == .repair)
    var child = pilots(proposed.trial)
    child.samples[0] = TrialSample(
        prompt: "screen1-01", pass: 0, correct: false, seconds: 31, firstText: 31, peakGiB: 19,
        decodeRate: nil, thermal: "nominal", emptyAnswer: true, deadline: true)
    let next = try Discovery.next(rows + [child], plan: searchPlan())
    #expect(next.trial != child.trial && next.parent != child.trial)
}

@Test func legacyDiscoveryEvidenceStillReplays() throws {
    let options = AutoOptions(depth: .discovery, searchVersion: 1).protected
    var rows = [TrialResult]()
    for _ in 0..<(Discovery.starting(1).count + options.steps) {
        rows.append(pilots(try Discovery.next(rows, plan: searchPlan(), version: 1).trial))
    }
    var old = AutoEvidence(
        options: options, pilotSHA256: String(repeating: "b", count: 64), pilots: rows,
        reusedBaseline: nil, inventory: Discovery.inventory(rows, version: 1))
    try Discovery.verify(old, plan: searchPlan(), complete: true)
    old.pilots[0].samples[0].deadline = true
    #expect(throws: AppFailure.self) { try Discovery.verify(old, plan: searchPlan(), complete: true) }
}
