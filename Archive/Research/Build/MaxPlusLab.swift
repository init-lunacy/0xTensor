import Foundation

/// A local, non-interactive tool for agents. JSON goes in and out. No UI, process control,
/// filesystem inputs, settings, model access, networking, or automatic application of a plan.
@main struct MaxPlusLab {
    struct Ranking: Encodable {
        let suiteSHA256: String
        let winner: String?
        var rows: [Entry]
    }
    struct Entry: Encodable {
        let id: String
        let points: Double?
        let accuracy, latency, firstText, peakGiB: Double
        let reportedRates: Int
    }
    static func output<T: Encodable>(_ value: T) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        FileHandle.standardOutput.write(try encoder.encode(value) + Data([10]))
    }
    static func read(_ capacity: Int) throws -> Data {
        try FileHandle.standardInput.readDocument(limit: capacity)
    }
    static func main() {
        do {
            switch CommandLine.arguments.dropFirst().first {
            case "template": try output(Experiment())
            case "validate": try output(Experiment.importPlan(read(Experiment.capacity)))
            case "studio-rank", "studio-packet", "studio-validate":
                let command = CommandLine.arguments[1]
                let campaign = try JSONDecoder().decode(Campaign.self, from: read(96 << 20))
                let report = try campaign.report()
                if campaign.plan.isComparison && command != "studio-rank" {
                    throw AppFailure("Use the reviewed Research summary for comparison runs.")
                }
                if command == "studio-packet" {
                    try output(AgentPacket(campaign, report: report))
                } else if command == "studio-validate" {
                    guard CommandLine.arguments.count == 3 else {
                        throw AppFailure("Supply a proposal as one JSON argument and a run on stdin.")
                    }
                    let proposal = try StudioProposal.parse(Data(CommandLine.arguments[2].utf8))
                    try output(
                        proposal.reviewed(
                            for: campaign.plan.options.source, available: campaign.plan.device.available)
                    )
                } else {
                    try output(report)
                }
            case "diagnose":
                let run = try JSONDecoder().decode(Measurement.self, from: read(4 << 20))
                try run.validateReplay()
                guard let evidence = run.automatic else {
                    throw AppFailure("Choose a discovery report.")
                }
                try output(SearchReview(evidence, plan: run.plan))
            case "rank":
                let run = try JSONDecoder().decode(Measurement.self, from: read(4 << 20))
                try run.validateReplay()
                let entries = run.results.map { row in
                    Entry(
                        id: row.id,
                        points: run.automatic == nil
                            ? row.score(run.plan) : AutoSelection.points(row, plan: run.plan),
                        accuracy: row.accuracy,
                        latency: row.median, firstText: row.first, peakGiB: row.peak,
                        reportedRates: row.speeds.count)
                }
                try output(Ranking(suiteSHA256: run.suiteSHA256, winner: run.winner?.id, rows: entries))
            default:
                throw AppFailure(
                    "Use template, validate < plan.json rank < results.json or diagnose < results.json.")
            }
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
}
