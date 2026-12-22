import Foundation

/// Legacy plan exchange only supports registered parameters. Identity,
/// scoring, protection, the model path and invocation remain app-owned.
struct StudioProposal: Codable, Sendable {
    var schema = 1
    let model: String
    var backends: [StudioBackend]
    var axes: [StudioAxis]
    var method: StudioMethod
    var seed: UInt64
    var budget: Int
    var finalists: Int

    init(_ options: StudioOptions) {
        schema = options.tuning == nil ? 1 : 3
        model = options.source.id
        backends = options.backends
        axes = options.supported.filter { options.axes.contains($0) }
        method = options.method
        seed = options.seed
        budget = options.budget
        finalists = options.finalists
    }
    static let capacity = 16 << 10
    static func parse(_ data: Data) throws -> Self {
        guard data.count <= capacity,
            let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            Set(fields.keys) == [
                "schema", "model", "backends", "axes", "method", "seed", "budget", "finalists",
            ]
        else { throw AppFailure("A proposal must match the Studio template and fit within 16 KB.") }
        return try JSONDecoder().decode(Self.self, from: data)
    }
    func reviewed(for source: StudioSource, available: [StudioBackend]) throws -> StudioOptions {
        var o = schema == 3 ? StudioOptions.current : StudioOptions()
        o.source = source
        o.backends = backends
        o.axes = axes
        o.method = method
        o.seed = seed
        o.budget = budget
        o.finalists = finalists
        guard [1, 3].contains(schema), source.id == model, backends.allSatisfy(available.contains),
            Set(axes).isSubset(of: Set(o.supported)), budget >= 2
        else {
            throw AppFailure("The proposal requests a different model or unsupported settings.")
        }
        if schema == 3 { _ = try Domain(o) } else { _ = try ParameterSpace(o) }
        return o
    }
}

struct AgentPacket: Encodable {
    struct Dimension: Encodable {
        let backend: StudioBackend
        let parameter: StudioAxis
        let values: [String]
    }
    let template: StudioProposal
    let parameters: [Dimension]
    let hardware: DeviceStamp
    let evidence: CampaignReport
    let slowMisses: [String]
    private let researchSummary: ResearchSnapshot?
    var suggestedInvestigation: String?
    var checksToPreserve: [String]?
    init(_ campaign: Campaign, report: CampaignReport) {
        let o = campaign.plan.options
        template = StudioProposal(o)
        parameters = campaign.plan.device.available.flatMap { backend in
            o.dimensions(backend)
                .map {
                    Dimension(backend: backend, parameter: $0, values: o.choices($0))
                }
        }
        hardware = campaign.plan.device
        evidence = report
        researchSummary = try? ResearchSnapshot(run: campaign, report: report)
        if let study = report.study {
            checksToPreserve = [
                "Two fresh Max Plus controls", "Starting model comparison", "Two passes of 106",
                "Original 14 each pass", "Required tools each pass", "Memory, thermal and power gates",
                "Paired timing interval",
            ]
            if !report.agentReview {
                suggestedInvestigation = study.nextAction
            } else {
                switch study.limitingFactor {
                case .tool:
                    suggestedInvestigation =
                        "Classify failed tool calls on independent prompts. Test a bounded compatibility change and verify the worker still rejects unsupported operations."
                case .memory:
                    suggestedInvestigation =
                        "Measure the working set across prompt lengths. Propose an engine-supported residency control and test peak allocation under the current cap."
                case .output:
                    suggestedInvestigation =
                        "Compare matched output lengths, reasoning budgets and completion limits. Verify retained quality before recommending a new stop rule."
                case .startup:
                    suggestedInvestigation =
                        "Profile repeated setup on identical weights and identify which changes can safely reuse the resident process."
                default:
                    suggestedInvestigation =
                        "Compare failure classes on fresh holdouts. Propose one new observable intervention and a matched experiment."
                }
            }
        }
        let misses = campaign.at(.pilot).flatMap(\.result.samples).filter { !$0.correct }
        let grouped = Dictionary(grouping: misses, by: \.prompt)
        let costs = grouped.mapValues { rows in rows.reduce(0.0) { $0 + $1.seconds } }
        slowMisses = costs.keys.sorted { a, b in
            let x = costs[a] ?? 0
            let y = costs[b] ?? 0
            return x == y ? a < b : x > y
        }
    }
    // The classic plan template needs model identity for round-trip review. Evidence
    // sharing uses the same redacted boundary as the explicit research preview.
    private enum CodingKeys: String, CodingKey {
        case template, parameters, summary, suggestedInvestigation, checksToPreserve
    }
    func encode(to encoder: any Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(template, forKey: .template)
        try box.encode(parameters, forKey: .parameters)
        try box.encodeIfPresent(researchSummary, forKey: .summary)
        try box.encodeIfPresent(suggestedInvestigation, forKey: .suggestedInvestigation)
        try box.encodeIfPresent(checksToPreserve, forKey: .checksToPreserve)
    }

}
