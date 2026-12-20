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
    private(set) var status = "Ready to compare"
    private(set) var issue: String?
    private(set) var progress = 0.0
    private(set) var report: Measurement?
    private(set) var interrupted: Measurement?
    private(set) var recent: [Measurement] = []
    private(set) var buildSummary: String?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private let builder = ModelBuilder()
    @ObservationIgnored private var closing = false
    @ObservationIgnored let archive = MeasurementArchive()

    // MARK: - Saved runs

    func show(_ run: Measurement) {
        guard !running, recent.contains(where: { $0.date == run.date }) else { return }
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
    }

    func updateStatus(_ message: String) { status = message }
    func updateProgress(completed: Int, total: Int) { progress = Double(completed) / Double(total) }

    func cancel() {
        guard running else { return }
        status = "Stopping…"
        job?.cancel()
        builder.cancel()
        studio.cancelImport()
    }
    func shutdown() {
        benchmark.cancel()
        closing = true
        cancel()
    }

    // MARK: - User actions

    func use(_ trial: Trial, in store: Workspace) {
        perform(store, restore: false) {
            if trial.profile.deployment != nil && trial.profile != store.engine.profile {
                self.status = "Verifying validated result…"
                try await self.studio.verifyWinner(trial, root: store.engine.root)
            }
            self.status = "Switching to " + trial.label
            try await store.engine.activate(trial.profile)
            try Task.checkCancellation()
            trial.profile.remember()
            store.effort = trial.effort
            UserDefaults.standard.set(trial.effort.rawValue, forKey: "defaultEffort")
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
        _ store: Workspace, restore: Bool, body: @escaping @MainActor () async throws -> Void
    ) {
        guard !running, !store.busy, !store.locked, !store.importing, !store.engine.loading, !store.setup.running, store.ready
        else {
            issue = "Finish the current task before starting another."
            return
        }
        store.voice.stop()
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
            guard !closing, restore || failed else { return }
            if engine.loading { engine.stop() }
            if wasOnline && (!engine.online || engine.profile != before) {
                let message = status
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
