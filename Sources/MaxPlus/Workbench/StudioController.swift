import AppKit
import Observation
import UniformTypeIdentifiers

@MainActor @Observable final class StudioController {
    var options = StudioOptions.current
    private(set) var imports = [ModelAsset]()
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
    @ObservationIgnored private let importer = ModelImport()

    func start(_ workspace: Workspace, resuming priorRun: Campaign? = nil) {
        let lab = workspace.lab
        let engine = workspace.engine
        let opts = priorRun?.plan.options ?? options
        var goals = priorRun?.plan.goals ?? lab.plan
        goals.corpus = .combined
        goals.repetitions = Stage.final.passes
        goals.maximumGiB = min(22, goals.maximumGiB)
        goals.shortlist = nil
        if !opts.strictFloor { goals.minimumAccuracy = 0 }
        lab.perform(workspace, restore: true) {
            self.active = true
            defer { self.active = false }
            self.message = nil
            self.current = nil
            self.report = nil
            self.showSession = true
            defer { Task { await self.refresh() } }
            guard !engine.online || engine.owns else { throw Listener.conflict }
            lab.updateStatus("Checking model and hardware…")
            let inputs = try await CampaignInputs(options: opts, goals: goals, root: engine.root)
            var runner = CampaignRunner(
                lab: lab, engine: engine, database: self.database, inputs: inputs
            )
            let decision = try await runner.execute(resuming: priorRun) { self.current = $0 }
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
        imports = await Task.detached {
            let folders =
                (try? FileManager.default.contentsOfDirectory(
                    at: StudioFiles.models, includingPropertiesForKeys: nil)) ?? []
            return folders.compactMap { try? ModelAsset.load($0) }.sorted { $0.id < $1.id }
        }.value
        do { recent = try await database.recent() } catch { message = error.localizedDescription }
    }
    func cancelImport() { importer.cancel() }
    func importModel(_ workspace: Workspace) {
        guard let selection = ModelImport.choose() else { return }
        let lab = workspace.lab
        let root = workspace.engine.root
        lab.perform(workspace, restore: true) {
            lab.updateStatus("Verifying local model and draft…")
            let id = try await self.importer.run(selection, root: root)
            await self.refresh()
            guard let item = self.imports.first(where: { $0.id == id }) else {
                throw AppFailure("Cannot read imported model.")
            }
            self.select(.imported(item))
            lab.updateStatus("Imported " + item.family)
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
            showSession = true
        } catch { message = error.localizedDescription }
    }

    func verifyWinner(_ trial: Trial, root: URL) async throws {
        guard let run = current, run.finished, report?.winner == trial else {
            throw AppFailure("Open the protected experiment and select its validated result.")
        }
        let device = try await StudioHardware.inspect(run.plan.options, root: root)
        guard device == run.plan.device else {
            throw AppFailure(
                "The model, hardware, power or runtime changed. Recheck before applying this result.")
        }
    }

}
