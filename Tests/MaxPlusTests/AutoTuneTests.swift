import Foundation
import Testing

@testable import MaxPlus

private let reference = AutoSelection.baseline
private let first = Trial(profile: Profile(routing: .apex), effort: .auto)
private let second = Trial(profile: Profile(weights: .apex32, routing: .apex), effort: .auto)

private func measured(
    _ trial: Trial, hits: Int, delay: Double, count: Int = 106, pass: Int = 0, peak: Double = 19.0
) -> TrialResult {
    let samples = (0..<count).map { i in
        TrialSample(
            prompt: (count == 8 ? "pilot" : "question") + String(i), pass: pass, correct: i < hits,
            seconds: delay, firstText: delay / 2, peakGiB: peak, decodeRate: 55, thermal: "nominal")
    }
    return TrialResult(trial: trial, samples: samples)
}
private func plan() -> Experiment {
    var plan = Experiment()
    plan.minimumAccuracy = 0
    plan.corpus = .combined
    plan.shortlist = [reference, first, second]
    return plan
}

@Test func preflightOptionsAreUniqueAndBounded() {
    var options = AutoOptions()
    let available = Set(Weights.allCases.filter { !$0.custom })
    let pilots = options.candidates(available: available)
    #expect(pilots.count == 3)
    #expect(!pilots.contains(reference))
    #expect(options.requestCount(pilots.count) == 448)
    options.depth = .exhaustive
    #expect(!options.candidates(available: available).contains(where: { $0.profile.weights.custom }))
    options.buildNew = true
    let grid = options.candidates(available: available)
    #expect(grid.count == 37)
    #expect(Set(grid.map(\.id)).count == grid.count)
    #expect(Set(grid.map(\.profile.weights)) == Set(Weights.allCases))
    options.includeGreedy = false
    #expect(!options.candidates(available: available).contains { $0.profile.routing == .greedy })
}

@Test func pilotChoiceIgnoresOrderAndRejectsIncompleteRows() {
    let a = measured(first, hits: 8, delay: 2, count: 8)
    let b = measured(second, hits: 7, delay: 0.2, count: 8)
    let c = measured(reference, hits: 7, delay: 0.1, count: 7)
    #expect(AutoSelection.finalists([a, b, c], goals: plan(), limit: 2) == [first, second])
    #expect(AutoSelection.finalists([c, b, a], goals: plan(), limit: 1) == [first])
    let tie = measured(second, hits: 8, delay: 2, count: 8)
    #expect(
        AutoSelection.finalists([tie, a], goals: plan(), limit: 1)
            == AutoSelection.finalists([a, tie], goals: plan(), limit: 1))
}

@Test func accuracyAndTimeCannotBeTradedAwayByAuto() {
    let base = measured(reference, hits: 96, delay: 2)
    func select(_ candidate: TrialResult) -> Trial? {
        AutoSelection.winner([base, candidate], plan: plan())?.trial
    }
    #expect(select(measured(first, hits: 95, delay: 0.1)) == reference)
    #expect(select(measured(first, hits: 96, delay: 1.96)) == reference)
    #expect(select(measured(first, hits: 96, delay: 1.92)) == first)
    #expect(select(measured(first, hits: 97, delay: 2.02)) == reference)
    #expect(select(measured(first, hits: 97, delay: 2)) == first)
    #expect(select(measured(first, hits: 100, delay: 1, peak: 23)) == reference)
    var strict = plan()
    strict.minimumAccuracy = 100
    #expect(AutoSelection.winner([base, measured(first, hits: 100, delay: 1)], plan: strict) == nil)
}

@Test func autoRankingReplaysAndRejectsChangedPilotOrShape() throws {
    var run = try Measurement(plan: plan(), probes: [])
    run.results = [
        measured(reference, hits: 96, delay: 2), measured(first, hits: 96, delay: 1.7),
        measured(second, hits: 92, delay: 1.2),
    ]
    let a = measured(first, hits: 8, delay: 1, count: 8)
    let b = measured(second, hits: 8, delay: 2, count: 8)
    run.automatic = AutoEvidence(
        options: AutoOptions(recheck: false), pilotSHA256: String(repeating: "a", count: 64),
        pilots: [a, b],
        reusedBaseline: nil)
    #expect(run.winner == nil)
    run.finished = true
    let replay = try JSONDecoder().decode(MaxPlus.Measurement.self, from: JSONEncoder().encode(run))
    try replay.validateReplay()
    #expect(replay.winner?.trial == first)
    var broken = replay
    broken.results[1].samples.removeLast()
    #expect(throws: AppFailure.self) { try broken.validateReplay() }
    broken = replay
    broken.automatic = AutoEvidence(
        options: AutoOptions(recheck: false), pilotSHA256: String(repeating: "a", count: 64),
        pilots: [b, b],
        reusedBaseline: nil)
    #expect(throws: AppFailure.self) { try broken.validateReplay() }
    #expect(throws: AppFailure.self) { try Experiment.importPlan(JSONEncoder().encode(plan())) }
}

@Test func emptyLibraryDefersKeychainAndDoesNotClobberConcurrentCreation() async throws {
    let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: temp) }
    let fresh = Vault(folder: temp)
    #expect(try await fresh.load().chats.isEmpty)
    let url = temp.appending(path: "Library.v1")
    let marker = Data("concurrent library".utf8)
    try marker.write(to: url)
    await #expect(throws: AppFailure.self) { try await fresh.save(Library()) }
    #expect(try Data(contentsOf: url) == marker)
}

@Test func legacyProfileAndCalibratedKeysAreDistinct() throws {
    let old = try JSONDecoder().decode(
        Profile.self, from: Data(#"{"weights":"focus","runtime":"tuned","compactKV":false}"#.utf8))
    #expect(old == Profile())
    #expect(old.key == "focus-tuned-int8")
    #expect(Profile(routing: .apex).key != old.key)
    #expect(Profile(routing: .apex).key != Profile(routing: .greedy).key)
    #expect(Profile(weights: .apex32, routing: .apex).key != Profile(routing: .apex).key)
}

@Test func protectingTheOriginalFourteenCatchesOffsettingChanges() {
    func score(_ trial: Trial, miss: Int, time: Double) -> TrialResult {
        TrialResult(
            trial: trial,
            samples: (0..<106).map { n in
                TrialSample(
                    prompt: (n < 14 ? "app-" : "extended-") + String(n), pass: 0, correct: n != miss,
                    seconds: time, firstText: time / 2, peakGiB: 19, decodeRate: nil, thermal: "nominal")
            })
    }
    let rows = [score(reference, miss: 40, time: 2), score(first, miss: 5, time: 1)]
    #expect(AutoSelection.winner(rows, plan: plan())?.trial == first)
    #expect(AutoSelection.winner(rows, plan: plan(), protectRegression: true)?.trial == reference)
}

@Test func closingControlCanVetoTheFasterCandidate() throws {
    let base = measured(reference, hits: 96, delay: 2.09)
    let fast = measured(first, hits: 96, delay: 1.23)
    let rows = [base, fast]
    #expect(AutoSelection.winner(rows, plan: plan())?.trial == first)
    let improved = measured(reference, hits: 98, delay: 1.42)
    #expect(AutoSelection.winner(rows, plan: plan(), closingControl: improved)?.trial == reference)
    let close = measured(reference, hits: 96, delay: 1.24)
    #expect(AutoSelection.winner(rows, plan: plan(), closingControl: close)?.trial == reference)
    #expect(AutoSelection.winner(rows, plan: plan(), closingControl: base)?.trial == first)
    var run = try Measurement(plan: plan(), probes: [])
    run.results = rows + [measured(second, hits: 95, delay: 1)]
    run.automatic = AutoEvidence(
        options: AutoOptions(), pilotSHA256: String(repeating: "b", count: 64),
        pilots: [
            measured(first, hits: 8, delay: 1, count: 8), measured(second, hits: 8, delay: 2, count: 8),
        ], reusedBaseline: nil)
    run.finished = true
    #expect(run.winner == nil)
    #expect(throws: AppFailure.self) { try run.validateReplay() }
    run.automatic?.closingControl = improved
    try run.validateReplay()
    #expect(run.winner?.trial == reference)
}

@Test func adaptiveCutExpandsForTiesAndGivesSpeedOneSeat() throws {
    let config = AutoOptions(
        depth: .exhaustive, finalists: 3, buildNew: true, repeatFinal: true,
        protectRegression: true, adaptive: true)
    let grid = config.candidates(available: Set(Weights.allCases))
    #expect(config.requestCount(37) == 1548)
    var rows = grid.enumerated().map { i, t in measured(t, hits: 8, delay: Double(i + 1), count: 8) }
    let picks = AdaptiveScreen.next(rows, plan: plan(), limit: 3)
    #expect(picks.count == 16)
    #expect(AdaptiveScreen.next(rows.reversed(), plan: plan(), limit: 3) == picks)
    rows[36] = measured(grid[36], hits: 7, delay: 0.5, count: 8)
    #expect(AdaptiveScreen.next(rows, plan: plan(), limit: 3).last == grid[36])
    rows[36] = measured(grid[36], hits: 6, delay: 0.5, count: 8)
    #expect(!AdaptiveScreen.next(rows, plan: plan(), limit: 3).contains(grid[36]))
}

@Test func adaptiveReplayRejectsSurvivorSubstitutionAndQuestionReuse() throws {
    var options = AutoOptions(depth: .exhaustive, finalists: 3, adaptive: true)
    options.recheck = false
    let grid = options.candidates(available: [.focus, .apex32])
    func screen(_ t: Trial, first: Bool) -> TrialResult {
        let ids = first ? Array(AdaptiveScreen.ids.prefix(8)) : Array(AdaptiveScreen.ids.suffix(12))
        return TrialResult(
            trial: t,
            samples: ids.map {
                TrialSample(
                    prompt: $0, pass: 0, correct: true, seconds: 1, firstText: 1,
                    peakGiB: 19, decodeRate: nil, thermal: "nominal")
            })
    }
    let initial = grid.map { screen($0, first: true) }
    let next = AdaptiveScreen.next(initial, plan: plan(), limit: 3)
    let follow = next.map { screen($0, first: false) }
    let evidence = AutoEvidence(
        options: options, pilotSHA256: String(repeating: "f", count: 64),
        pilots: initial, reusedBaseline: nil, followup: follow)
    let winners = try evidence.validateRounds(plan: plan(), finalIDs: [])
    #expect(winners.count == 3)
    var broken = evidence
    broken.followup?.removeLast()
    #expect(throws: AppFailure.self) { try broken.validateRounds(plan: plan(), finalIDs: []) }
    #expect(throws: AppFailure.self) {
        try evidence.validateRounds(plan: plan(), finalIDs: ["screen1-12"])
    }
    broken.followup = Array(follow.reversed())
    #expect(throws: AppFailure.self) { try broken.validateRounds(plan: plan(), finalIDs: []) }
}

@Test func processInspectionRejectsAnInvalidPID() throws {
    let identity = try Listener.identity(getpid())
    #expect(!identity.executable.isEmpty)
    #expect(
        identity.cwd
            == URL(filePath: FileManager.default.currentDirectoryPath).resolvingSymlinksInPath().path)
    #expect(throws: AppFailure.self) { try Listener.identity(-1) }
}

@Test func completedEmptyAnswersCostTimeAndNeverCountAsHits() throws {
    let partial = Turn(question: "Question", mode: .local, effort: .auto, thought: "No final text")
    #expect(throws: AppFailure.self) {
        try ChatClient.finish(partial, elapsed: 12, purpose: .chat)
    }
    let failed = try ChatClient.finish(partial, elapsed: 12, purpose: .benchmark)
    #expect(failed.seconds == 12)
    #expect(failed.state == .failed)
    let probe = Probe(id: "empty", q: "Question", pattern: ".*", answer: nil, tool: nil)
    #expect(!probe.accepts(failed))
    var correct = partial
    correct.answer = "Text"
    #expect(try probe.accepts(ChatClient.finish(correct, elapsed: 1, purpose: .benchmark)))
}

@Test func resumeChecksOrderedProfilesAndFreshSuite() throws {
    let options = AutoOptions(recheck: true, adaptive: true)
    let inventory = options.candidates(available: [.focus, .apex32])
    let hash = String(repeating: "a", count: 64)
    let fresh = try MaxPlus.Measurement(plan: plan(), probes: [])
    var saved = fresh
    let row = TrialResult(
        trial: inventory[0],
        samples: AdaptiveScreen.ids.prefix(8).map {
            TrialSample(
                prompt: $0, pass: 0, correct: true, seconds: 1, firstText: 1, peakGiB: 19,
                decodeRate: nil, thermal: "nominal")
        })
    saved.automatic = AutoEvidence(
        options: options, pilotSHA256: hash, pilots: [row],
        reusedBaseline: nil, inventory: inventory)
    let rows = try saved.screeningPrefix(
        matching: fresh, options: options, candidates: inventory, hash: hash)
    #expect(rows.map(\.trial) == [inventory[0]])
    #expect(throws: AppFailure.self) {
        try saved.screeningPrefix(
            matching: fresh, options: options, candidates: inventory, hash: "changed")
    }
    #expect(throws: AppFailure.self) {
        try saved.screeningPrefix(
            matching: fresh, options: options, candidates: inventory.reversed(), hash: hash)
    }
    saved.automatic?.pilots[0].samples.removeLast()
    #expect(throws: AppFailure.self) {
        try saved.screeningPrefix(matching: fresh, options: options, candidates: inventory, hash: hash)
    }
}
