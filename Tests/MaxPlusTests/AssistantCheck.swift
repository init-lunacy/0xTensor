import CryptoKit
import Foundation
@testable import MaxPlus

/// Independent of the protected question corpus. Only closed outcomes leave this workspace.
enum AssistantCheck {
    enum Outcome: String, Codable, Sendable {
        case passed, incomplete, invalidArtifact, incorrectValues
    }
    struct Result: Codable, Sendable {
        let fixtureID, fingerprint: String
        let first, correction: Outcome
        let seconds: [Double]
        var passed: Bool { first == .passed && correction == .passed }
    }
    private struct Identity: Encodable {
        let input, correction, expected, grader, date, schema: String
    }
    static let fixtureID = "local-chart-correction-v1"
    static let instruction = "Use this local CSV to create exactly one max-ui bar chart with the three item labels and values, and no other items:\n"
    static let table = "item,value\nAster,12\nBirch,27\nCedar,9\n"
    static let correction = "Correction: Birch is 18, not 27. Replace the chart with the corrected three values. Return exactly one max-ui chart and no other items."
    static var fingerprint: String {
        get throws {
            try StudioFiles.fingerprint(Identity(
                input: instruction + table, correction: correction,
                expected: "Aster=12,Birch=27,Cedar=9;Aster=12,Birch=18,Cedar=9",
                grader: "exact-label-value-chart-only-v1", date: "2026-12-16",
                schema: WidgetGuide.hint))
        }
    }

    /// The caller owns exclusive execution and activation. This never starts or installs an engine.
    static func evaluate(profile: Profile, runtime: RuntimeChoice, root: URL, effort: Effort = .auto)
        async throws -> Result
    {
        try await evaluate(profile: profile, runtime: runtime, root: root, effort: effort) {
            plan, vault, root in
            try await ChatClient.generate(plan, vault: vault, root: root)
        }
    }

    /// Injection is confined to transport, so tests exercise production serialization and grading.
    static func evaluate(
        profile: Profile, runtime: RuntimeChoice, root: URL, effort: Effort = .auto,
        generate: @Sendable (RequestPlan, Vault, URL) async throws -> Turn
    ) async throws -> Result {
        guard runtime == profile.runtime else { throw AppFailure("Assistant check runtime mismatch.") }
        let folder = URL.temporaryDirectory.resolvingSymlinksInPath()
            .appending(path: "AssistantCheck-" + UUID().uuidString)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let vault = Vault(folder: folder, key: SymmetricKey(size: .bits256))
        let input = folder.appending(path: "table.csv")
        try Data(table.utf8).write(to: input, options: .withoutOverwriting)
        let question = instruction
            + (try String(contentsOf: input, encoding: .utf8))
        var history = [Turn]()
        var outcomes = [Outcome]()
        var seconds = [Double]()
        for (index, text) in [question, correction].enumerated() {
            try Task.checkCancellation()
            var plan = RequestPlan(turns: history, current: Turn(question: text, mode: .local, effort: effort))
            plan.runtime = runtime
            plan.suppliedText = text + "\n\n" + WidgetGuide.hint
            // No benchmark seed or route override: use the activated production profile.
            let start = ProcessInfo.processInfo.systemUptime
            let reply = try await generate(plan, vault, root)
            try Task.checkCancellation()
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            let artifact = folder.appending(path: "reply-\(index).json")
            try JSONEncoder().encode(reply).write(to: artifact, options: .withoutOverwriting)
            let restored = try JSONDecoder().decode(Turn.self, from: Data(contentsOf: artifact))
            outcomes.append(grade(restored, corrected: index == 1))
            seconds.append(elapsed)
            history.append(restored)
        }
        return Result(fixtureID: fixtureID, fingerprint: try fingerprint,
                      first: outcomes[0], correction: outcomes[1], seconds: seconds)
    }

    static func grade(_ turn: Turn, corrected: Bool) -> Outcome {
        guard turn.state == .complete else { return .incomplete }
        let stream = WidgetStream(turn.answer, streaming: false)
        guard stream.blocks.count == 1, let block = stream.blocks.first, block.complete,
            let document = try? WidgetParser.parse(block.source), document.items.count == 1,
            case let .chart(points, style, _) = document.items[0].content, style == "bar"
        else { return .invalidArtifact }
        let expected: [String: Double] = ["Aster": 12, "Birch": corrected ? 18 : 27, "Cedar": 9]
        guard points.count == expected.count,
            points.allSatisfy({ expected[$0.label] == $0.value })
        else { return .incorrectValues }
        return .passed
    }
}
