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
