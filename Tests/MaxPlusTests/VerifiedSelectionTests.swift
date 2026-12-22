import Foundation
import Testing
@testable import MaxPlus

private struct SelectionFixture {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let domain = "selection-test-" + UUID().uuidString
    var store: SelectionStore {
        SelectionStore(url: folder.appending(path: "Selection.json"), defaults: UserDefaults(suiteName: domain)!)
    }
    func clean() {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults.standard.removePersistentDomain(forName: domain)
    }
}
private let originalSelection = ModelSelection(profile: Profile(), effort: .auto)
private let effortSelection = ModelSelection(profile: Profile(), effort: .low)

@Test func selectionReadsLegacyChoicesWithoutReplacingThem() throws {
    let fixture = SelectionFixture()
    defer { fixture.clean() }
    let store = fixture.store
    let legacy = Profile(weights: .apex32)
    store.defaults.set(try JSONEncoder().encode(legacy), forKey: "preferredProfile")
    store.defaults.set("low", forKey: "defaultEffort")
    #expect(try store.load().current == .init(profile: legacy, effort: .low))
    #expect(!FileManager.default.fileExists(atPath: store.url.path))
    try store.saveEffort(.auto)
    #expect(try store.load().current == .init(profile: legacy, effort: .auto))
    #expect(store.defaults.string(forKey: "defaultEffort") == "low")
}

@Test @MainActor func verifiedEffortOnlySwitchAlwaysValidatesAndCommitsTogether() async throws {
    let fixture = SelectionFixture()
    defer { fixture.clean() }
    let store = fixture.store
    var events: [String] = []
    let runID = UUID()
    try await VerifiedSelectionSwitch(selections: store) { choice in
        let committed = try store.load()
        #expect(committed.pending == nil)
        #expect(committed.current == choice)
        #expect(throws: AppFailure.self) { _ = try store.reserve() }
        events.append("publish")
    }.apply(
        target: effortSelection, previous: originalSelection, wasOnline: true, runID: runID,
        validate: { events.append("validate") }, activate: { target in
            events.append("activate")
            let pending = try #require(store.load().pending)
            #expect(pending.runID == runID)
            #expect(pending.target == target)
            #expect(try store.load().current == originalSelection)
        }, check: { events.append("ordinary request") }, restore: { _, _ in events.append("restore") })
    #expect(events == ["validate", "activate", "ordinary request", "validate", "publish"])
    let saved = try store.load()
    #expect(saved.current == effortSelection)
    #expect(saved.previous == originalSelection)
    #expect(saved.previousWasOnline == true)
    #expect(saved.verifiedRunID == runID)
    #expect(saved.pending == nil)
}

@Test @MainActor func staleEvidenceDoesNotBeginAnActivation() async throws {
    let fixture = SelectionFixture()
    defer { fixture.clean() }
    var effects = 0
    await #expect(throws: AppFailure.self) {
        try await VerifiedSelectionSwitch(selections: fixture.store).apply(
            target: effortSelection, previous: originalSelection, wasOnline: true, runID: UUID(),
            validate: { throw AppFailure("stale or missing run") },
            activate: { _ in effects += 1 }, check: { effects += 1 }, restore: { _, _ in effects += 1 })
    }
    #expect(effects == 0)
    #expect(!FileManager.default.fileExists(atPath: fixture.store.url.path))
}

@Test @MainActor func postActivationMismatchRestoresSelectionWithoutCommitting() async throws {
    let fixture = SelectionFixture()
    defer { fixture.clean() }
    var validations = 0
    var restored: ModelSelection?
    await #expect(throws: AppFailure.self) {
        try await VerifiedSelectionSwitch(selections: fixture.store).apply(
            target: effortSelection, previous: originalSelection, wasOnline: true, runID: UUID(),
            validate: {
                validations += 1
                if validations == 2 { throw AppFailure("dependencies changed") }
            }, activate: { _ in }, check: { }, restore: { selection, online in
                restored = selection
                #expect(online)
            })
    }
    #expect(validations == 2)
    #expect(restored == originalSelection)
    #expect(try fixture.store.load().current == originalSelection)
    #expect(try fixture.store.load().pending == nil)
}

@Test @MainActor func failedActivationAndRestorationRetainRecoverableIntentAcrossRelaunch() async throws {
    let fixture = SelectionFixture()
    defer { fixture.clean() }
    await #expect(throws: AppFailure.self) {
        try await VerifiedSelectionSwitch(selections: fixture.store).apply(
            target: effortSelection, previous: originalSelection, wasOnline: false, runID: UUID(),
            validate: { }, activate: { _ in throw AppFailure("load failed") }, check: { },
            restore: { _, _ in throw AppFailure("missing prior assets") })
    }
    #expect(try fixture.store.load().pending?.target == effortSelection)
    var recovered = false
    // A fresh store reads the same durable intent; retry does not activate the target.
    try await VerifiedSelectionSwitch(selections: fixture.store).recover { selection, online in
        #expect(selection == originalSelection)
        #expect(!online)
        recovered = true
    }
    #expect(recovered)
    #expect(try fixture.store.load().current == originalSelection)
    #expect(try fixture.store.load().pending == nil)
}

@Test @MainActor func cancellingVerificationDoesNotCancelRestoration() async throws {
    let fixture = SelectionFixture()
    defer { fixture.clean() }
    let task = Task { @MainActor in
        try await VerifiedSelectionSwitch(selections: fixture.store).apply(
            target: effortSelection, previous: originalSelection, wasOnline: true, runID: UUID(),
            validate: { }, activate: { _ in
                withUnsafeCurrentTask { $0?.cancel() }
            }, check: { Issue.record("Cancelled activation reached ordinary request") },
            restore: { selection, _ in
                try Task.checkCancellation()
                #expect(selection == originalSelection)
            })
    }
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(try fixture.store.load().pending == nil)
    #expect(try fixture.store.load().current == originalSelection)
}

@Test func selectionRejectsConcurrentIntentAndCorruptRecords() throws {
    let fixture = SelectionFixture()
    defer { fixture.clean() }
    let store = fixture.store
    try store.begin(previous: originalSelection, wasOnline: true, target: effortSelection, runID: UUID())
    #expect(throws: AppFailure.self) { try store.saveEffort(.none) }
    #expect(throws: AppFailure.self) {
        try store.begin(previous: effortSelection, wasOnline: true, target: originalSelection, runID: UUID())
    }
    #expect(try store.load().pending?.previous == originalSelection)
    try Data("damaged".utf8).write(to: store.url, options: .atomic)
    #expect(throws: (any Error).self) { try store.load() }
}

@Test @MainActor func revertClearsOnlyTheOneStepUndoAfterSuccess() async throws {
    let fixture = SelectionFixture()
    defer { fixture.clean() }
    let store = fixture.store
    try store.begin(previous: originalSelection, wasOnline: false, target: effortSelection, runID: UUID())
    try store.commit()
    #expect(try store.load().previousWasOnline == false)
    try await VerifiedSelectionSwitch(selections: store).apply(
        target: originalSelection, previous: effortSelection, wasOnline: true, runID: nil, reverting: true,
        validate: { }, activate: { _ in }, check: { }, restore: { _, _ in })
    #expect(try store.load().current == originalSelection)
    #expect(try store.load().previous == nil)
    #expect(try store.load().verifiedRunID == nil)
    #expect(try store.load().pending == nil)
}

@Test @MainActor func firstSelectionHasNoPhantomPredecessorAndExcludesOtherWriters() async throws {
    let fixture = SelectionFixture()
    defer { fixture.clean() }
    let store = fixture.store
    let change = VerifiedSelectionSwitch(selections: store)
    let target = ModelSelection(profile: Profile(weights: .imprint), effort: .high)
    await #expect(throws: AppFailure.self) {
        try await change.replaceUnavailable(target: target, recovery: false) {
            #expect(throws: AppFailure.self) { try fixture.store.saveEffort(.high) }
            #expect(throws: AppFailure.self) { _ = try fixture.store.reserve() }
            throw AppFailure("No reply")
        } validate: {}
    }
    #expect(!store.hasSavedChoice)
    try await change.replaceUnavailable(target: target, recovery: false) {} validate: {}
    let record = try store.load()
    #expect(record.current == target && record.previous == nil && record.pending == nil)
    await #expect(throws: AppFailure.self) {
        try await change.replaceUnavailable(target: originalSelection, recovery: false) {
            Issue.record("Unexpected replacement")
        } validate: {}
    }
}

@Test @MainActor func recoveryKeepsEvidenceAndRejectsSupersededOrNewerFormats() async throws {
    let fixture = SelectionFixture()
    defer { fixture.clean() }
    let store = fixture.store
    let change = VerifiedSelectionSwitch(selections: store)
    try store.begin(previous: originalSelection, wasOnline: false, target: effortSelection, runID: nil)
    let pending = try Data(contentsOf: store.url)
    #expect(throws: AppFailure.self) { try store.saveManual(originalSelection) }
    await #expect(throws: CancellationError.self) {
        try await change.replaceUnavailable(target: effortSelection, recovery: true) {} validate: {
            throw CancellationError()
        }
    }
    #expect(try Data(contentsOf: store.url) == pending)
    try await change.replaceUnavailable(target: effortSelection, recovery: true) {} validate: {}
    #expect(try store.load().current == effortSelection)
    #expect(try store.load().pending == nil)
    let backups = try FileManager.default.contentsOfDirectory(at: fixture.folder, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "backup" }
    #expect(backups.count == 1)
    #expect(try Data(contentsOf: #require(backups.first)) == pending)
    let future = Data(#"{"version":42}"#.utf8)
    await #expect(throws: AppFailure.self) {
        try await change.replaceUnavailable(target: originalSelection, recovery: true) {
            try future.write(to: store.url, options: .atomic)
        } validate: {}
    }
    await #expect(throws: AppFailure.self) {
        try await change.replaceUnavailable(target: originalSelection, recovery: true) {
            Issue.record("Unexpected probe")
        } validate: {}
    }
    #expect(try Data(contentsOf: store.url) == future)
}

@Test @MainActor func damagedSelectionDoesNotStartThroughHomeOrSettings() async throws {
    let fixture = SelectionFixture()
    defer { fixture.clean() }
    let records = fixture.store
    try records.saveManual(originalSelection)
    let corrupt = Data("incomplete".utf8)
    try corrupt.write(to: records.url)
    let workspace = Workspace(vault: Vault(folder: fixture.folder), selections: records)
    workspace.locked = false
    await workspace.start()
    #expect(workspace.ready && workspace.recoveryIssue != nil)
    #expect(!workspace.acceptsCommands && !workspace.engine.loading)
    await workspace.connectEngine()
    #expect(!workspace.engine.loading && !workspace.engine.online)
    #expect(try Data(contentsOf: records.url) == corrupt)
    try await VerifiedSelectionSwitch(selections: records).replaceUnavailable(
        target: effortSelection, recovery: true, verify: {}, validate: {})
    #expect(try records.load().current == effortSelection)
}

@Test @MainActor func publicationFailureKeepsDurableSelectionWithoutCompensation() async throws {
    let fixture = SelectionFixture()
    defer { fixture.clean() }
    let store = fixture.store
    var restored = false
    let change = VerifiedSelectionSwitch(selections: store) { _ in throw AppFailure("Router unavailable") }
    await #expect(throws: AppFailure.self) {
        try await change.apply(target: effortSelection, previous: originalSelection, wasOnline: true,
            runID: nil, validate: {}, activate: { _ in }, check: {}, restore: { _, _ in restored = true })
    }
    let record = try store.load()
    #expect(!restored && record.pending == nil && record.current == effortSelection)
    try store.reserve().close()
}
