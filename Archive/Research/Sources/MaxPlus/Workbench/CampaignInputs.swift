import Foundation

/// Bind the live questions to the same fingerprints and IDs used during replay.
/// The scheduler and the research API never need the answers in this object.
struct CampaignInputs {
    let plan: CampaignPlan
    private let bank, final: [Probe]
    private let lookup: [String: Probe]

    init(options opts: StudioOptions, goals: Experiment, root: URL, proof: ProfileProof? = nil, intent: TuneIntent? = nil) async throws {
        let device = try await StudioHardware.inspect(opts, root: root)
        if opts.tuning?.permitEdits == true
            && ((opts.axes.contains(.weights) && opts.source.edits)
                || (opts.axes.contains(.selector) && opts.source.asset == nil))
        {
            try ModelBuilder.checkDiscoveryInputs(root)
        }
        guard let url = Bundle.main.url(forResource: "screening", withExtension: "json") else {
            throw AppFailure("Missing screening suite.")
        }
        bank =
            opts.observes
            ? opts.bankDesign.pool
            : try JSONDecoder().decode([Probe].self, from: Data(contentsOf: url))
        final = try Corpus.combined.load()
        guard opts.observes || bank.map(\.id) == AdaptiveScreen.ids,
            Set((bank + final).map(\.q)).count == bank.count + final.count
        else {
            throw AppFailure("Invalid screening suite.")
        }
        plan = CampaignPlan(
            version: intent != nil ? 5 : (proof == nil ? 3 : 4), options: opts, goals: goals, device: device,
            bankHash: try StudioFiles.fingerprint(bank),
            suiteHash: try StudioFiles.fingerprint(final), finalIDs: final.map(\.id),
            toolIDs: final.filter { !($0.tool ?? "").isEmpty }.map(\.id), proof: proof, intent: intent)
        try plan.validate()
        lookup = Dictionary(uniqueKeysWithValues: bank.map { ($0.id, $0) })
    }

    func probes(for job: JobSpec) throws -> [Probe] {
        if let screen = job.screen {
            return try screen.map { id in
                guard let item = lookup[id] else {
                    throw AppFailure("Unknown screening item.")
                }
                return item
            }
        } else {
            return job.stage.full ? final : Array(bank[job.stage.range])
        }
    }
}
