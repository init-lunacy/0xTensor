import AppKit
import Observation
import UniformTypeIdentifiers

/// One exclusive job at a time. Experiments never change the saved profile.
@MainActor @Observable final class OptimizationLab {
    var plan = Experiment()
    var options = AutoOptions(adaptive: true)
    let studio = StudioController()
    let benchmark = BenchmarkController()
    private(set) var running = false
    private(set) var activating: String?
    private(set) var appliedProfiles = 0
    private(set) var canRevert = false
    private(set) var savedRunID: UUID?
    private var verifiedSession: (id: UUID, trial: Trial, launch: Date, device: DeviceStamp, scoped: Bool)?

    func profileStatus(in store: Workspace) -> String? {
        let engine = store.engine
        guard engine.online, !running, !engine.proofSession else { return nil }
        let trial = Trial(profile: engine.profile, effort: store.effort)
        if let savedRunID {
            guard let session = verifiedSession, session.id == savedRunID,
                session.launch == engine.started, session.trial == trial,
                session.device.lowPower == ProcessInfo.processInfo.isLowPowerModeEnabled,
                session.device.power == StudioHardware.power, ["nominal", "fair"].contains(StudioHardware.thermal)
            else { return "Needs recheck" }
            return session.scoped ? "Studio 106 · warm" : "Optimized"
        }
        if let run = studio.current, run.plan.reference == trial, studio.report?.winner != nil {
            return run.plan.intent == nil || studio.replicatedRun == run.id ? "Review improvement" : "Needs repeat"
        }
        if studio.diagnostic?.trial == trial { return "Measured" }
        return nil
    }
    @ObservationIgnored let selections: SelectionStore
    private(set) var status = "Ready to compare"
    private(set) var issue: String?
    private(set) var progress = 0.0
    var live = MeasurementActivity()
    private(set) var report: Measurement?
    private(set) var interrupted: Measurement?
    private(set) var recent: [Measurement] = []
    private(set) var buildSummary: String?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private let builder = ModelBuilder()
    @ObservationIgnored private(set) var closing = false
    @ObservationIgnored let archive: MeasurementArchive
    init(archive: MeasurementArchive = MeasurementArchive(), selections: SelectionStore = SelectionStore()) {
        self.archive = archive
        self.selections = selections
        refreshRevert()
    }

    func refreshRevert() {
        let record = try? selections.load()
        savedRunID = record?.verifiedRunID
        canRevert = record?.pending != nil || record?.previous != nil
    }

    func recoverSelection(in store: Workspace) async throws {
        do {
            try await VerifiedSelectionSwitch(selections: selections).recover { selection, online in
                try await store.restoreEngine(selection, online: online)
            }
            refreshRevert()
        } catch {
            refreshRevert()
            status = "Check engine"
            issue = "Could not restore the interrupted model switch. " + error.localizedDescription
            throw error
        }
    }

    func applyVerified(runID: UUID, trial: Trial, in store: Workspace) {
        perform(store, restore: false, recoverFailure: false) {
            self.activating = trial.label
            defer { self.activating = nil; self.refreshRevert() }
            self.status = "Verifying reviewed result…"
            try await self.studio.verifyReference(runID: runID, in: store)
            let before = ModelSelection(profile: store.engine.profile, effort: store.effort)
            try await VerifiedSelectionSwitch(selections: self.selections).apply(
                target: .init(profile: trial.profile, effort: trial.effort),
                previous: before, wasOnline: store.engine.online, runID: runID,
                validate: {
                    guard !store.locked, !self.closing else { throw CancellationError() }
                    guard store.engine.owns || !store.engine.online else {
                        throw AppFailure("The web launcher owns this engine. Stop it before switching.")
                    }
                    try await self.studio.verifyApplication(runID: runID, trial: trial, root: store.engine.root)
                    guard !store.locked, !self.closing else { throw CancellationError() }
                    if try self.selections.load().pending != nil {
                        guard store.engine.online, store.engine.owns, store.engine.profile == trial.profile else {
                            throw AppFailure("The active engine changed while applying this result.")
                        }
                    } else {
                        guard store.engine.profile == before.profile, store.effort == before.effort else {
                            throw AppFailure("The selected model or thinking setting changed before application.")
                        }
                        if store.engine.online && !store.engine.owns {
                            throw AppFailure("The web launcher owns this engine. Stop it before switching.")
                        }
                    }
                }, activate: { selection in
                    self.status = "Switching to " + trial.label
                    try await store.engine.activate(selection.profile)
                }, check: {
                    try await self.studio.checkActive(trial, engine: store.engine)
                }, restore: { selection, online in
                    self.status = "Restoring previous selection…"
                    try await store.restoreEngine(selection, online: online)
                })
            store.effort = trial.effort
            if let run = self.studio.current, run.id == runID {
                self.verifiedSession = (runID, trial, store.engine.started, run.plan.device, run.plan.isComparison)
            }
            self.appliedProfiles += 1
            self.status = "Active · " + trial.label
        }
    }

    func revert(in store: Workspace) {
        perform(store, restore: false, recoverFailure: false) {
            defer { self.refreshRevert() }
            if try self.selections.load().pending != nil {
                try await self.recoverSelection(in: store)
                self.status = "Previous selection restored"
                return
            }
            let record = try self.selections.load()
            guard let previous = record.previous else {
                throw AppFailure("There is no previous selection to restore.")
            }
            let root = store.engine.root
            self.activating = previous.profile.label
            defer { self.activating = nil }
            try await VerifiedSelectionSwitch(selections: self.selections).apply(
                target: previous,
                previous: .init(profile: store.engine.profile, effort: store.effort),
                wasOnline: store.engine.online, runID: nil, reverting: true,
                validate: {
                    guard !store.locked, !self.closing else { throw CancellationError() }
                    try await Task.detached { try previous.profile.verifyModel(at: root, thorough: true) }.value
                    guard !store.locked, !self.closing else { throw CancellationError() }
                }, activate: { selection in
                    if record.previousWasOnline == false {
                        try await store.engine.drain()
                    } else {
                        try await store.engine.activate(selection.profile)
                    }
                }, check: {
                    if record.previousWasOnline == false {
                        guard !store.engine.online, !store.engine.owns else { throw AppFailure("Could not stop the owned engine.") }
                        return
                    }
                    guard store.engine.online, store.engine.owns, store.engine.profile == previous.profile else {
                        throw AppFailure("Could not confirm the restored engine.")
                    }
                }, restore: { selection, online in try await store.restoreEngine(selection, online: online) })
            store.effort = previous.effort
            self.appliedProfiles += 1
            self.status = "Previous selection restored"
        }
    }

    // MARK: - Saved runs

    func show(_ run: Measurement) {
        guard !running, recent.contains(where: { $0.date == run.date }) else { return }
        live = MeasurementActivity()
        report = run
        issue = nil
        status = "Saved run"
    }

    func loadLastRun() {
        guard !running else { return }
        (recent, interrupted) = archive.load()
        if report == nil { report = recent.first }
    }

    func checkpoint(_ run: Measurement, at path: URL) throws {
        try JSONEncoder().encode(run).write(to: path, options: .atomic)
        report = run
        if run.finished, let winner = run.winner {
            // Re-score comparable historical measurements under the current priorities.
            let prior = recent.filter {
                $0.finished && $0.date < run.date && $0.system == run.system &&
                    $0.ramBytes == run.ramBytes && $0.suiteSHA256 == run.suiteSHA256 &&
                    $0.plan.repetitions == run.plan.repetitions
            }.flatMap(\.results).compactMap { $0.score(run.plan) }
            live.record(winner.id, score: winner.score(run.plan), prior: prior)
        }
    }

    func updateStatus(_ message: String) { status = message }
    func updateProgress(completed: Int, total: Int) { progress = Double(completed) / Double(total) }

    func cancel() {
        guard running else { return }
        status = "Stopping…"
        job?.cancel()
        builder.cancel()
    }
    func shutdown() {
        benchmark.cancel()
        closing = true
        cancel()
    }

    // MARK: - User actions

    func use(_ trial: Trial, in store: Workspace) {
        perform(store, restore: false) {
            self.activating = trial.profile.label
            defer { self.activating = nil }
            if trial.profile.deployment != nil && trial.profile != store.engine.profile {
                self.status = "Verifying validated result…"
                try await self.studio.verifyWinner(trial, root: store.engine.root)
            }
            self.status = "Switching to " + trial.label
            try await store.engine.activate(trial.profile)
            try Task.checkCancellation()
            try self.selections.saveManual(.init(profile: trial.profile, effort: trial.effort))
            store.effort = trial.effort
            self.refreshRevert()
            self.appliedProfiles += 1
            self.status = "Active · " + trial.label
        }
    }
    func build(_ weights: Weights, in store: Workspace) {
        guard weights.custom else { return }
        perform(store, restore: true) {
            self.buildSummary = nil
            self.status = "Releasing model memory…"
            try await store.engine.drain()
            try await self.calibrate(weights, root: store.engine.root)
            self.status = "Built " + weights.label
        }
    }
    func run(in store: Workspace) {
        let intent = plan
        perform(store, restore: true) {
            try intent.validate()
            self.report = nil
            let probes = try intent.corpus.load()
            let engine = store.engine
            for weights in intent.weights where !weights.available(engine.root) {
                guard weights.custom else {
                    throw AppFailure("Missing local files for " + weights.label)
                }
                self.status = "Preparing " + weights.label
                try await engine.drain()
                try await self.calibrate(weights, root: engine.root)
            }
            try await self.measure(intent, probes: probes, engine: engine)
        }
    }
    func autoTune(
        in store: Workspace, baseline: Measurement? = nil,
        continuing previous: Measurement? = nil
    ) {
        let options = (previous?.automatic?.options ?? options).protected
        var goals = previous?.plan ?? plan
        if options.depth == .discovery { goals.maximumGiB = min(22, goals.maximumGiB) }
        goals.corpus = .combined
        goals.repetitions = options.repeatFinal ? 2 : 1
        if !options.customFloor { goals.minimumAccuracy = 0 }
        let candidates = options.candidates(
            available: Set(Weights.allCases.filter { $0.available(store.engine.root) }))
        perform(store, restore: true) {
            self.report = nil
            try await self.race(
                goals: goals, options: options, candidates: candidates, engine: store.engine,
                baseline: baseline, continuing: previous)
        }
    }

    // MARK: - Exclusive engine ownership and restoration

    func perform(
        _ store: Workspace, restore: Bool, recoverFailure: Bool = true,
        afterRestore: (@MainActor (Bool, Double) async throws -> Void)? = nil,
        body: @escaping @MainActor () async throws -> Void
    ) {
        guard !running, !benchmark.active, !store.catalog.busy, !store.changingEngine, !store.busy, !store.locked, !store.importing, !store.engine.loading, !store.setup.running, !store.voice.active, !store.live.active, store.phoneTurn == nil, store.ready
        else {
            issue = "Finish the current task before starting another."
            return
        }
        live = MeasurementActivity()
        running = true
        issue = nil
        progress = 0
        let engine = store.engine
        let before = engine.profile
        let wasOnline = engine.online
        let activityID = UUID()
        store.presence.begin(id: activityID, category: .tune)
        job = Task {
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled],
                reason: "Measuring local model performance")
            defer {
                store.presence.finish(id: activityID, outcome:
                    Task.isCancelled || closing ? .cancelled : issue == nil ? .succeeded : .failed)
                ProcessInfo.processInfo.endActivity(activity)
                if Task.isCancelled || closing || issue != nil { live = MeasurementActivity() }
                running = false
                job = nil
                loadLastRun()
            }
            var failed = false
            do {
                try Task.checkCancellation()
                try await body()
                progress = 1
            } catch {
                failed = true
                status = Task.isCancelled ? "Stopped" : "Needs attention"
                if !Task.isCancelled { issue = error.localizedDescription }
            }
            guard !closing, restore || (failed && recoverFailure) else {
                if (try? selections.load().pending) != nil { status = "Check engine" }
                return
            }
            let cleanupStart = ProcessInfo.processInfo.systemUptime
            if engine.loading { engine.stop() }
            if wasOnline && (!engine.online || engine.profile != before || engine.proofSession) {
                let message = status
                activating = before.label
                defer { activating = nil }
                status = "Restoring " + before.label + "…"
                do {
                    try await Task { @MainActor in
                        guard !self.closing else { return }
                        try await engine.activate(before)
                    }.value
                    status = message
                } catch {
                    issue =
                        (issue.map { $0 + " " } ?? "") + "Could not restore \(before.label). "
                        + error.localizedDescription
                    status = "Check engine"
                }
            } else if !wasOnline && engine.owns {
                engine.stop()
            }
            if let afterRestore {
                let restored = wasOnline
                    ? engine.online && engine.owns && !engine.proofSession && engine.profile == before
                    : !engine.owns
                do { try await afterRestore(restored, ProcessInfo.processInfo.systemUptime - cleanupStart) }
                catch {
                    issue = (issue.map { $0 + " " } ?? "") + error.localizedDescription
                    status = "Check experiment storage"
                }
            }
        }
    }

    func calibrate(_ weight: Weights, root: URL, recipe: DiscoveryRecipe? = nil) async throws {
        let summary = try await builder.run(weight, root: root, recipe: recipe) { message, fraction in
            self.status = message
            if recipe == nil { self.progress = fraction }
        }
        if recipe == nil { buildSummary = summary }
    }

    private func measure(_ intent: Experiment, probes: [Probe], engine: Engine) async throws {
        var run = try Measurement(plan: intent, probes: probes)
        report = run
        var done = 0
        let path = try archive.newRun()
        try checkpoint(run, at: path)
        for trial in intent.trials {
            let row = try await evaluate(
                trial, probes: probes, passes: intent.repetitions, engine: engine, stage: "Measuring",
                done: &done, total: intent.count)
            run.results.append(row)
            try checkpoint(run, at: path)
        }
        try Task.checkCancellation()
        run.finished = true
        try run.validateReplay()
        try checkpoint(run, at: path)
        status = run.winner.map { "Selected " + $0.trial.label } ?? "No candidate met your limits"
    }

    // MARK: - File exchange

    func propose() {
        guard !running else { return }
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.json]
        guard picker.runModal() == .OK, let file = picker.url else { return }
        do {
            let value = try Experiment.importPlan(
                StudioFiles.readDocument(file, limit: Experiment.capacity))
            plan = value
            issue = nil
            status = "Proposal loaded · Review before running"
        } catch { issue = error.localizedDescription }
    }
    func exportPlan(_ results: Bool) {
        let picker = NSSavePanel()
        picker.allowedContentTypes = [.json]
        picker.nameFieldStringValue = results ? "Max Plus results.json" : "Max Plus plan.json"
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try results ? encoder.encode(report) : encoder.encode(plan)
            try data.write(to: url, options: .atomic)
        } catch { issue = error.localizedDescription }
    }
    func revealRuns() {
        do {
            try archive.prepare()
            NSWorkspace.shared.open(archive.folder)
        } catch { issue = error.localizedDescription }
    }

}
