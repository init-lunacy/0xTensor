import Foundation
import Testing

@testable import MaxPlus

@Test func researchExpressionHasNoAmbientAuthority() throws {
    for input in [
        "", "quality +", "build gain", "1", "nan 1 +", "risk 11 *", "risk -inf *", "load /tmp/a",
        "eval()", "score protected +", "risk\nneg", String(repeating: "gain ", count: 52),
    ] {
        #expect(throws: AppFailure.self) { try ResearchScore(input) }
    }
    let f = try ResearchScore("pressure 0.05 0.13 select gain +")
    #expect(abs(f.adjustment { $0 == .pressure ? 1 : 0.01 } - 0.06) < 1e-10)
    #expect(try ResearchScore("uncertainty 10 *").adjustment { _ in 1 } == 0.25)
    #expect(try ResearchScore("risk 10 * neg").adjustment { _ in 1 } == -0.25)
}

@Test func closedProposalSchemaRejectsUntrustedFields() throws {
    let p = ResearchProposal(
        kind: .policy, title: "Profile cost", hypothesis: "Balance cost.", formula: "cost neg")
    let data = try JSONEncoder().encode(p)
    #expect(try ResearchProposal.parse(data) == p)
    var fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    for key in [
        "command", "scores", "winner", "model", "protectedRun", "path", "budget", "recipe", "parent",
    ] {
        fields[key] = "untrusted"
        let bytes = try JSONSerialization.data(withJSONObject: fields)
        #expect(throws: (any Error).self) { try ResearchProposal.parse(bytes) }
        fields[key] = nil
    }
    var o = StudioOptions.current
    o.research = ResearchProposal(kind: .idea, title: "Idea", hypothesis: "A new implementation.")
    #expect(throws: AppFailure.self) { try Domain(o) }
    for mix in [
        StudioAxis.mixes[0], ProjectionMix(high: 22, strength: 90, family: .attention),
        ProjectionMix(high: 8, strength: 126, family: .all),
    ] {
        let invalid = ResearchProposal(kind: .recipe, title: "Mix", hypothesis: "Test", recipe: mix)
        #expect(throws: AppFailure.self) { try invalid.validate() }
    }
}

@Test func proposalShelfIsIdempotentAndRejectsFileSubstitution() throws {
    let folder = URL(filePath: FileManager.default.currentDirectoryPath).appending(
        path: ".build/" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let shelf = ResearchShelf(folder: folder)
    let p = ResearchProposal(kind: .idea, title: "Memory", hypothesis: "Compare warm and cold starts.")
    #expect(try shelf.submit(p) == shelf.submit(p))
    #expect(try shelf.list() == [p])
    #expect(throws: AppFailure.self) { try shelf.load("../sneak") }
    let target = folder.appending(path: p.id + ".json")
    let other = folder.appending(path: "other")
    try JSONEncoder().encode(p).write(to: other)
    try Data("{}".utf8).write(to: target)
    #expect(throws: (any Error).self) { try shelf.load(p.id) }
    try FileManager.default.removeItem(at: target)
    try FileManager.default.createSymbolicLink(at: target, withDestinationURL: other)
    #expect(throws: AppFailure.self) { try shelf.load(p.id) }
    #expect(try shelf.list().isEmpty)
}

private func researchPlan(_ proposal: ResearchProposal) throws -> CampaignPlan {
    var options = StudioOptions.current
    options.research = proposal
    options.axes = [.routing, .cache]
    options.backends = [.tuned, .stock]
    options.budget = 4
    var goals = Experiment()
    goals.corpus = .combined
    goals.repetitions = 2
    goals.minimumAccuracy = 0
    let digest = String(repeating: "3", count: 64)
    let device = DeviceStamp(
        chip: "Fixture", system: "test", engineHash: digest, modelHash: digest,
        cores: 10, gpuCores: 10, bytes: 32 << 30, lowPower: false,
        power: "AC", available: options.backends)
    return CampaignPlan(
        version: 3, options: options, goals: goals, device: device,
        bankHash: try StudioFiles.fingerprint(options.bankDesign.pool), suiteHash: digest,
        finalIDs: (0..<106).map { ($0 < 14 ? "app-" : "outside-") + String($0) },
        toolIDs: ["outside-80"])
}

@Test func researchReviewBindsBudgetPermissionsContextAndOriginalFile() throws {
    let folder = URL.temporaryDirectory.resolvingSymlinksInPath().appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let shelf = ResearchShelf(folder: folder)
    let proposal = ResearchProposal(kind: .policy, title: "Cost", hypothesis: "Balance cost.", formula: "cost neg")
    _ = try shelf.submit(proposal)
    let plan = try researchPlan(proposal)
    let authorization = try ResearchAuthorization(plan: plan)
    try authorization.verify(plan, shelf: shelf)
    var changed = plan
    changed.options.budget += 1
    #expect(throws: AppFailure.self) { try authorization.verify(changed, shelf: shelf) }
    changed = plan
    changed.options.tuning?.permitEdits.toggle()
    #expect(throws: AppFailure.self) { try authorization.verify(changed, shelf: shelf) }
    changed = plan
    changed.options.seed += 1
    #expect(throws: AppFailure.self) { try authorization.verify(changed, shelf: shelf) }
    changed = plan
    changed.options.protectedRun = false
    #expect(throws: AppFailure.self) { try authorization.verify(changed, shelf: shelf) }
    try shelf.dismiss(proposal.id)
    #expect(throws: AppFailure.self) { try authorization.verify(plan, shelf: shelf) }
    _ = try shelf.submit(proposal)
    try Data("{}".utf8).write(to: folder.appending(path: proposal.id + ".json"))
    #expect(throws: (any Error).self) { try authorization.verify(plan, shelf: shelf) }
}

@Test func controlledResearchRequiresCoveredStableCompleteEvidence() {
    func eligible(
        enabled: Bool = true, enough: Bool = true, unstable: Bool = false,
        hasFinal: Bool = true, stop: StopReason = .plateau,
        broken: Bool = false, missing: Bool = false
    ) -> Bool {
        StudyReview.controlledResearchEligible(
            controlled: true, enabled: enabled, enough: enough, protected: true,
            resumed: false, unstable: unstable, validated: false,
            hasFinal: hasFinal, hasLeader: true, stop: stop,
            brokenProvider: broken, missingTelemetry: missing)
    }
    #expect(eligible())
    #expect(eligible(stop: .coverage))
    #expect(!eligible(enough: false))
    #expect(!eligible(enabled: false))
    #expect(!eligible(unstable: true))
    #expect(!eligible(hasFinal: false))
    #expect(!eligible(stop: .budget))
    #expect(!eligible(stop: .time))
    #expect(!eligible(broken: true))
    #expect(!eligible(missing: true))
}

@Test func agentEvidenceExportOmitsProtectedIDsAndUnneededIdentity() throws {
    let proposal = ResearchProposal(kind: .policy, title: "Cost", hypothesis: "Balance cost.", formula: "cost neg")
    let run = Campaign(plan: try researchPlan(proposal), prior: [])
    let report = CampaignReport(
        frontier: [], coverage: 0, total: 0, checks: [], winner: nil, unstable: false,
        summary: "Fixture", outstandingAxes: [], agentReview: false, methods: [], persistentMisses: [])
    let snapshot = try ResearchSnapshot(run: run, report: report)
    #expect(snapshot.proposal == nil && snapshot.model == "Installed model")
    let packet = AgentPacket(run, report: report)
    let data = try JSONEncoder().encode(packet)
    let text = String(decoding: data, as: UTF8.self)
    for secret in ["outside-80", "finalIDs", "suiteHash", "engineHash", "modelHash", "slowMisses", "persistentMisses"] {
        #expect(!text.contains(secret))
    }
    #expect(try StudioProposal.parse(JSONEncoder().encode(packet.template)).model == run.plan.options.source.id)
}
