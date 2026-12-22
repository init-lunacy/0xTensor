import Foundation

/// An idea can nominate an unanswered routing comparison. Its text is display
/// only. A parent token names an exact local result and an allowed change.
struct TuneResearch: Codable, Equatable, Sendable {
    let run: UUID
    let proposal: String
    let question: String

    static func questions(for run: Campaign) throws -> [String: String] {
        guard run.finished, let intent = run.plan.intent, !intent.isSplash else { return [:] }
        let tested = Set(intent.trials.map(\.profile.routing))
        let identity = try StudioFiles.fingerprint(run)
        var result = [String: String]()
        for route in Routing.allCases where route != .standard && !tested.contains(route) {
            result[route.rawValue] = try StudioFiles.fingerprint([identity, route.rawValue])
        }
        return result
    }

    static func review(_ item: ResearchProposal, original: Campaign, shared: ResearchSnapshot?) throws -> TuneIntent {
        try item.validate()
        try original.validate()
        let choices = try questions(for: original)
        guard item.kind == .idea, let question = item.parent, shared?.routingQuestions == choices,
              let key = choices.first(where: { $0.value == question })?.key,
              let route = Routing(rawValue: key), let intent = original.plan.intent else {
            throw AppFailure("This idea needs its original, locally shared comparison.")
        }
        var preferences = intent.preferences
        preferences.alternateRoute = route
        let source = Self(run: original.id, proposal: item.id, question: question)
        return try TuneIntent(baseline: intent.baseline, preferences: preferences, research: source)
    }

    func verify(plan: CampaignPlan, original: Campaign, shelf: ResearchShelf) throws {
        let expected = try Self.review(shelf.load(proposal), original: original, shared: shelf.shared())
        guard original.id == run, expected == plan.intent,
              original.plan.device == plan.device, original.plan.bankHash == plan.bankHash,
              original.plan.suiteHash == plan.suiteHash else {
            throw AppFailure("The reviewed proposal, hardware or workload changed.")
        }
    }
}
