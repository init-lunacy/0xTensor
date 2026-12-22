import AppKit
import Observation
import UniformTypeIdentifiers

@MainActor @Observable final class StudioController {
    var options = StudioOptions.current
    var preferences = TunePreferences()
    private(set) var savedProfiles = [TuneProfileReference]()
    private(set) var exposures = 0
    private(set) var previousPilotSeconds: Double?
    private(set) var replicatedRun: UUID?
    var researchAuthorization: ResearchAuthorization?
    var diagnostic: MacDiagnostic?
    var assistantResult: (Trial, AssistantCheck.Result)?
    private(set) var recent = [Campaign]()
    private(set) var current: Campaign?
    private(set) var report: CampaignReport?
    var message: String?
    var showSession = false
    private(set) var active = false
    @ObservationIgnored private let database: KnowledgeStore = {
        #if DEBUG
            if CommandLine.arguments.contains("--verify-auto") {
                let scratch = URL.temporaryDirectory.resolvingSymlinksInPath()
                return KnowledgeStore(
                    folder: scratch.appending(path: "StudioAudit-" + UUID().uuidString))
            }
        #endif
        return KnowledgeStore()
    }()

    func start(_ workspace: Workspace, resuming priorRun: Campaign? = nil, comparison: ProfileProof? = nil, tuning: TuneIntent? = nil) {
        let lab = workspace.lab
        let engine = workspace.engine
        let proof = priorRun?.plan.proof ?? comparison
        let intent = priorRun?.plan.intent ?? tuning
        let opts = priorRun?.plan.options ?? intent?.options ?? proof?.options ?? options
        var goals = priorRun?.plan.goals ?? intent?.goals ?? lab.plan
        goals.corpus = .combined
        goals.repetitions = Stage.final.passes
        goals.maximumGiB = min(22, goals.maximumGiB)
        goals.shortlist = nil
        if proof != nil && priorRun == nil && !options.strictFloor { goals.minimumAccuracy = 0 }
        if !opts.strictFloor { goals.minimumAccuracy = 0 }
        var pendingRun: UUID?
        lab.perform(workspace, restore: true, afterRestore: { restored, duration in
            guard intent != nil, let run = self.current, run.id == pendingRun else { return }
            let closed = try await self.database.closeTune(run, restored: restored, cleanup: duration)
            self.current = closed
            if !closed.finished { self.report = nil }
            try await self.updateCoverage(closed)
            await self.refresh()
        }) {
            let start = ProcessInfo.processInfo.systemUptime
            self.replicatedRun = nil
            self.active = true
            defer { self.active = false }
            self.message = nil
            self.current = nil
            self.report = nil
            self.showSession = true
            defer { if intent == nil { Task { await self.refresh() } } }
            guard !engine.online || engine.owns else { throw Listener.conflict }
            lab.updateStatus("Checking model and hardware…")
            if let baseline = intent?.baseline ?? proof?.baseline {
                try StudioHardware.requireHeadroom()
                guard engine.online, engine.owns, !engine.proofSession,
                    baseline == Trial(profile: engine.profile, effort: workspace.effort) else {
                    throw AppFailure("Activate the original profile and effort before comparing.")
                }
            }
            let inputs = try await CampaignInputs(options: opts, goals: goals, root: engine.root, proof: proof, intent: intent)
            try await self.verifyResearch(inputs.plan)
            if opts.research != nil {
                guard priorRun == nil, let authorization = self.researchAuthorization else {
                    throw AppFailure("Review the current research proposal before starting a fresh search.")
                }
                try authorization.verify(inputs.plan)
            }
            var runner = CampaignRunner(
                lab: lab, engine: engine, database: self.database, inputs: inputs
            )
            runner.preflightStarted = start
            let decision = try await runner.execute(resuming: priorRun) {
                self.current = $0
                pendingRun = $0.id
            }
            self.report = decision
            lab.updateStatus(decision.summary)
        }
    }

    // MARK: - Search configuration

    var space: Domain? { try? Domain(options) }
    private(set) var inventory: ModelInventory?
    private(set) var hasInputs = true
    func discover(_ root: URL) async {
        let source = options.source
        inventory = nil
        hasInputs = (try? ModelBuilder.checkDiscoveryInputs(root)) != nil
        if !hasInputs { options.tuning?.permitEdits = false }
        do {
            let details = try await Task.detached { try StudioHardware.describe(source, root: root) }
                .value
            guard source == options.source, !Task.isCancelled else { return }
            inventory = details
        } catch {
            if source == options.source && !Task.isCancelled { message = error.localizedDescription }
        }
    }
    var limits: SearchLimits {
        get { options.tuning ?? SearchLimits() }
        set { options.tuning = newValue }
    }
    func depth(_ depth: SearchDepth) {
        limits.depth = depth
        if depth != .custom {
            options.budget = depth.pilots
            options.finalists = depth == .quick ? 1 : (depth == .balanced ? 2 : 3)
            limits.permitEdits = depth != .quick && hasInputs
            limits.minutes = 0
        }
    }
    var total: Int { options.replyLimit }

    // MARK: - File exchange

    func export(_ packet: Bool) {
        guard let run = current, let report else { return }
        let dialog = NSSavePanel()
        dialog.allowedContentTypes = [.json]
        dialog.nameFieldStringValue = packet ? "Studio review.json" : "Studio experiment.json"
        guard dialog.runModal() == .OK, let file = dialog.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
            let data =
                try packet ? encoder.encode(AgentPacket(run, report: report)) : encoder.encode(run)
            try data.write(to: file, options: .atomic)
        } catch { message = error.localizedDescription }
    }
    func propose() {
        let dialog = NSOpenPanel()
        dialog.allowedContentTypes = [.json]
        guard dialog.runModal() == .OK, let file = dialog.url else { return }
        do {
            let proposal = try StudioProposal.parse(
                StudioFiles.readDocument(file, limit: StudioProposal.capacity))
            let strict = options.strictFloor
            var proposed = try proposal.reviewed(
                for: options.source, available: StudioHardware.availability(options.source))
            proposed.strictFloor = strict
            proposed.tuning = limits
            proposed.planner = options.planner
            proposed.tuning?.depth = .custom
            proposed.useHistory = options.useHistory
            _ = try Domain(proposed)
            options = proposed
            message = "Proposal loaded. Review the settings before starting."
            showSession = false
        } catch { message = error.localizedDescription }
    }

    // MARK: - Models and history

    func select(_ source: StudioSource) {
        options.research = nil
        options.source = source
        options.backends = StudioHardware.availability(source)
        options.axes = options.supported
        message = nil
    }
    func refresh() async {
        do {
            recent = try await database.recent()
            savedProfiles = try await database.profiles()
        } catch { message = error.localizedDescription }
    }
    func saveProfile(_ name: String, run: UUID, trial: Trial) async {
        do {
            _ = try await database.saveProfile(name: name, run: run, trial: trial)
            savedProfiles = try await database.profiles()
            message = "Saved locally. Applying still requires verification."
        } catch { message = error.localizedDescription }
    }

    func inspect(_ profile: TuneProfileReference) async {
        do {
            let run = try await database.finished(profile.run)
            _ = try await database.resolveProfile(profile.id, plan: run.plan)
            await inspect(run)
        } catch { message = error.localizedDescription }
    }

    private func updateCoverage(_ run: Campaign) async throws {
        replicatedRun = nil
        previousPilotSeconds = nil
        exposures = run.plan.intent == nil ? 0 : try await database.exposureCount(run.plan)
        if let intent = run.plan.intent, run.finished {
            let history = try await database.discovery(run.plan, excluding: run.id)
            if !history.isEmpty {
                previousPilotSeconds = TrialResult.middle(history.map(\.cost)) * Double(intent.screenCount)
            }
        }
        if run.plan.intent != nil, run.finished, let winner = report?.winner,
           try await database.reproduced(run.id, trial: winner) {
            replicatedRun = run.id
        }
    }

    func inspect(_ run: Campaign) async {
        message = nil
        do {
            let matching = try await database.recent(context: run.plan.context())
            let previous = matching.first { $0.date < run.date && $0.plan.options.protectedRun }
            let decision = try await Task.detached { try run.report(previous: previous) }.value
            current = run
            report = decision
            try await updateCoverage(run)
            showSession = true
        } catch { message = error.localizedDescription }
    }

    private func verifyResearch(_ plan: CampaignPlan) async throws {
        guard let source = plan.intent?.research else { return }
        let original = try await database.finished(source.run)
        try source.verify(plan: plan, original: original, shelf: ResearchShelf())
    }

    func verifyReference(runID: UUID, in store: Workspace) async throws {
        let run = try await database.finished(runID)
        if let reference = run.plan.reference {
            guard store.engine.online, store.engine.owns, !store.engine.proofSession,
                Trial(profile: store.engine.profile, effort: store.effort) == reference else {
                throw AppFailure("Your current profile changed. Recheck the comparison.")
            }
        }
    }

    func verifyApplication(runID: UUID, trial: Trial, root: URL) async throws {
        let run = try await database.finished(runID)
        if run.plan.isComparison { try StudioHardware.requireHeadroom() }
        let live = try await CampaignInputs(options: run.plan.options, goals: run.plan.goals,
                                            root: root, proof: run.plan.proof, intent: run.plan.intent)
        try await verifyResearch(live.plan)
        if run.plan.intent != nil, try await !database.reproduced(runID, trial: trial) {
            throw AppFailure("Repeat this exact comparison locally before applying.")
        }
        let matches = try await Task.detached {
            try StudioFiles.fingerprint(live.plan) == StudioFiles.fingerprint(run.plan)
                && run.report().winner == trial
        }.value
        guard matches, current?.id == runID, report?.winner == trial,
              ["nominal","fair"].contains(StudioHardware.thermal) else {
            throw AppFailure("The comparison, selection or operating conditions changed. Recheck before applying.")
        }
    }

    func checkActive(_ trial: Trial, engine: Engine) async throws {
        let answer = try await MacDiagnostic.request("Reply with just the word Ready.", trial: trial, root: engine.root)
        let status = try await EngineStats.read()
        guard engine.online, engine.owns, engine.profile == trial.profile, !engine.proofSession,
            !answer.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AppFailure("Could not verify normal local chat.")
        }
        if trial.profile.deployment != nil { try EvidenceChecks.verify(answer.studioTrace, for: trial) }
        if let run = current, run.plan.isComparison {
            try StudioHardware.requireHeadroom(status, limitGiB: run.plan.goals.maximumGiB)
        }
        if let run = current, run.plan.intent?.isSplash == true,
           status.effectiveProvider?.splash?.sameModel(as: run.at(.final).first?.provider?.splash) != true {
            throw AppFailure("Splash loaded a different model layout or runtime.")
        }
        if current?.plan.isComparison == true && status.effectiveProvider?.matches(trial, proof: false) != true {
            throw AppFailure("Ordinary chat did not confirm the tested provider setting.")
        }
    }

    func verifyWinner(_ trial: Trial, root: URL) async throws {
        guard let run = current, !run.plan.isComparison, run.finished, report?.winner == trial else {
            throw AppFailure("Open the protected experiment and select its validated result.")
        }
        let device = try await StudioHardware.inspect(run.plan.options, root: root)
        guard device == run.plan.device else {
            throw AppFailure(
                "The model, hardware, power or runtime changed. Recheck before applying this result.")
        }
    }

}
