import Darwin
import Foundation

/// One explicitly shared, replaceable summary. Never enumerate the run store.
struct ResearchSnapshot: Codable, Sendable {
    struct Pilot: Codable, Sendable {
        let engine: String
        let settings: [String: String]
        let hits: Int
        let seconds, peakGiB: Double
        let limited: Bool
    }
    let model, chip: String
    let available: [String: [String]]
    let weights: [String: Int]
    let proposal: String?
    let pilots: [Pilot]
    let observation: ObservationSummary?
    let bottleneck: String?
    let verdict: String
    var routingQuestions: [String: String]?
    var workload: String?
    init(run: Campaign, report: CampaignReport) throws {
        let o = run.plan.options
        let space = try run.plan.isComparison ? nil : ParameterSpace(o)
        model = o.source.asset == nil ? "Installed model" : "Imported model"
        chip = run.plan.device.chip
        available = run.plan.intent.map { intent in
            let backend = intent.baseline.profile.deployment?.backend.rawValue ?? "splash"
            return [backend: intent.candidates.map { ($0.profile.deployment?.details ?? $0.profile.engineLabel) + " · " + $0.profile.routing.label }]
        } ?? Dictionary(
            uniqueKeysWithValues: run.plan.device.available.map {
                ($0.rawValue, o.dimensions($0).map(\.rawValue))
            })
        let g = run.plan.goals
        weights = [
            "quality": g.quality, "latency": g.latency, "firstText": g.firstText, "memory": g.memory,
            "throughput": g.throughput ?? 0,
        ]
        proposal = nil
        pilots = run.at(.pilot).map { row in
            if run.plan.intent?.isSplash == true, let receipt = row.provider?.splash {
                return Pilot(engine: "splash", settings: ["KV": receipt.format, "GPU share": String(receipt.gpu),
                    "Verify rows": receipt.verification], hits: row.result.hits, seconds: row.result.total,
                    peakGiB: row.result.peak, limited: !PilotObservation(row.job.index, row.result).complete)
            }
            if run.plan.isComparison, let deployed = row.job.trial.profile.deployment {
                var setting = deployed.backend == .llama
                    ? ["CPU threads": String(deployed.threads)]
                    : ["Prefill tokens": String(deployed.prefill ?? 256)]
                if run.plan.intent != nil { setting["Routing"] = row.job.trial.profile.routing.rawValue }
                return Pilot(engine: deployed.backend.rawValue, settings: setting, hits: row.result.hits,
                             seconds: row.result.total, peakGiB: row.result.peak,
                             limited: !PilotObservation(row.job.index, row.result).complete)
            }
            guard let space else {
                return Pilot(engine: "unknown", settings: [:], hits: 0, seconds: 0, peakGiB: 0, limited: true)
            }
            let group = space.segment(row.job.index)
            var values = [String: String]()
            for (axis, index) in zip(group.axes, group.point(row.job.index)) where index > 0 {
                values[axis.rawValue] = o.choices(axis)[index]
            }
            return Pilot(
                engine: group.backend.rawValue, settings: values, hits: row.result.hits,
                seconds: row.result.total, peakGiB: row.result.peak,
                limited: !PilotObservation(row.job.index, row.result).complete)
        }
        observation = report.study?.signals
        bottleneck = report.tuning?.reason ?? report.study?.limitingFactor?.rawValue
        if let intent = run.plan.intent {
            workload = intent.workload
            routingQuestions = try TuneResearch.questions(for: run)
        }
        verdict =
            report.unstable
            ? "unstable"
            : (run.plan.intent != nil && report.winner != nil
                ? "measured gain" : !o.protectedRun
                ? "screening" : (report.winner == nil ? "no winner" : "validated profile"))
    }
}

/// An inbox is a local exchange of untrusted data, never an execution queue.
/// Only the native review screen publishes or clears the optional snapshot.
struct ResearchShelf: Sendable {
    let folder: URL
    init(folder: URL = StudioFiles.root.appending(path: "Research")) { self.folder = folder }
    private var snapshot: URL { folder.appending(path: "shared.json") }
    private func prepare() throws {
        guard
            folder.standardizedFileURL.resolvingSymlinksInPath().path == folder.standardizedFileURL.path
        else { throw AppFailure("Research folder cannot be a link.") }
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard folder.resolvingSymlinksInPath().path == folder.path else {
            throw AppFailure("Unsafe research folder.")
        }
    }
    private func read(_ url: URL, limit: Int) throws -> Data {
        let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw AppFailure("Cannot open the requested research item.") }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= limit,
            info.st_uid == getuid(), info.st_nlink == 1, let bytes = try file.read(upToCount: limit + 1),
            bytes.count == info.st_size
        else { throw AppFailure("Expected a private, bounded research file.") }
        return bytes
    }
    private func location(_ id: String) throws -> URL {
        guard StudioFiles.isDigest(id) else { throw AppFailure("Invalid proposal ID.") }
        return folder.appending(path: id + ".json")
    }
    func load(_ id: String) throws -> ResearchProposal {
        try prepare()
        let bytes = try read(location(id), limit: ResearchProposal.capacity)
        let p = try ResearchProposal.parse(bytes)
        guard p.id == id else { throw AppFailure("Proposal identity changed.") }
        return p
    }
    private func names() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).filter {
            $0.hasSuffix(".json") && StudioFiles.isDigest(String($0.dropLast(5)))
        }.sorted()
    }
    func list() throws -> [ResearchProposal] {
        try prepare()
        return try names().prefix(64).compactMap { try? load(String($0.dropLast(5))) }
    }
    func submit(_ p: ResearchProposal) throws -> String {
        try p.validate()
        try prepare()
        let id = p.id
        let url = try location(id)
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try load(id)
            return id
        }
        guard try names().count < 64 else {
            throw AppFailure("Research inbox full. Review pending proposals in Studio.")
        }
        let data = try JSONEncoder().encode(p)
        guard data.count <= ResearchProposal.capacity else {
            throw AppFailure("Proposal exceeds the storage limit.")
        }
        let temp = folder.appending(path: UUID().uuidString + ".pending")
        try data.write(to: temp, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: temp) }
        guard renamex_np(temp.path, url.path, UInt32(RENAME_EXCL)) == 0 || errno == EEXIST else {
            throw AppFailure("Could not publish the proposal.")
        }
        _ = try load(id)
        return id
    }
    func dismiss(_ id: String) throws {
        _ = try load(id)
        try FileManager.default.removeItem(at: location(id))
    }
    func publish(_ item: ResearchSnapshot?) throws {
        try prepare()
        if let item {
            let data = try JSONEncoder().encode(item)
            guard data.count <= 262144 else { throw AppFailure("Summary too large.") }
            try data.write(to: snapshot, options: .atomic)
        } else if FileManager.default.fileExists(atPath: snapshot.path) {
            try FileManager.default.removeItem(at: snapshot)
        }
    }
    func shared() throws -> ResearchSnapshot? {
        try prepare()
        guard FileManager.default.fileExists(atPath: snapshot.path) else { return nil }
        return try JSONDecoder().decode(ResearchSnapshot.self, from: read(snapshot, limit: 262144))
    }
}

struct ResearchCheck: Codable, Sendable {
    struct Comparison: Codable, Sendable {
        let cases, better, worse, changed: Int
        let baseline, proposed, costPercent: Double
        let families: [String: Double]
    }
    let id, method, summary: String
    var comparison: Comparison?
    var recipeKey: String?
}

/// A review is valid only for the exact live plan. This receipt grants no execution authority.
struct ResearchAuthorization: Sendable {
    let proposalID, context: String
    init(plan: CampaignPlan) throws {
        guard let proposal = plan.options.research else { throw AppFailure("No research proposal.") }
        try proposal.check(plan.options)
        proposalID = proposal.id
        context = try StudioFiles.fingerprint(plan)
    }
    func verify(_ plan: CampaignPlan, shelf: ResearchShelf = ResearchShelf()) throws {
        guard let proposal = plan.options.research, proposal.id == proposalID,
            try StudioFiles.fingerprint(plan) == context,
            try shelf.load(proposalID) == proposal
        else { throw AppFailure("Research context or file changed. Check and review the proposal again.") }
        try proposal.check(plan.options)
        try plan.validate()
    }
}
