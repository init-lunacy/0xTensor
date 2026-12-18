import Foundation
import Testing

@testable import MaxPlus

private func focusEvidence() throws -> Campaign {
    let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    return try JSONDecoder().decode(
        Campaign.self,
        from: Data(contentsOf: root.appending(path: "Docs/Auto/Studio2/PortfolioRun.json")))
}
@Test func recordedCutMustNotMoveAfterFirstResult() throws {
    var run = try focusEvidence()
    try run.validate()
    run.finished = false
    run.rows = Array(run.rows.prefix(4))
    #expect(run.survivors(through: .pilot, limit: 2) == [9, 8])
    run.rows.append(try focusEvidence().rows[4])
    #expect(run.survivors(through: .pilot, limit: 2) == [9, 8])
}
