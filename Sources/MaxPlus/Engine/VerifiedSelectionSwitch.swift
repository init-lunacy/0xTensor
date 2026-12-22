import Foundation

/// The durable intent precedes engine effects. Cancellation never cancels restoration.
@MainActor struct VerifiedSelectionSwitch {
    let selections: SelectionStore

    private let publish: @MainActor (ModelSelection) throws -> Void

    init(selections: SelectionStore, publish: @escaping @MainActor (ModelSelection) throws -> Void = { _ in }) {
        self.selections = selections
        self.publish = publish
    }

    func apply(
        target: ModelSelection, previous: ModelSelection, wasOnline: Bool,
        runID: UUID?, reverting: Bool = false,
        validate: () async throws -> Void,
        activate: (ModelSelection) async throws -> Void,
        check: () async throws -> Void,
        restore: @escaping @MainActor (ModelSelection, Bool) async throws -> Void
    ) async throws {
        let lease = try selections.reserve()
        defer { try? lease.close() }
        try await validate()
        try Task.checkCancellation()
        try selections.begin(previous: previous, wasOnline: wasOnline, target: target, runID: runID, reverting: reverting)
        do {
            try await activate(target)
            try Task.checkCancellation()
            try await check()
            try await validate()
            try Task.checkCancellation()
            try selections.commit()
        } catch {
            let failure = error
            do {
                try await restorePending(restore: restore)
            } catch {
                throw AppFailure(failure.localizedDescription + " Could not restore the previous selection. Check engine. " + error.localizedDescription)
            }
            throw failure
        }
        // Publication still holds the lease. A failure here leaves the committed choice intact.
        try publish(target)
    }

    /// Only first use or a Mac-confirmed recovery may omit a predecessor.
    /// The candidate stays private, so a crash leaves the original state authoritative.
    func replaceUnavailable(
        target: ModelSelection, recovery: Bool,
        verify: () async throws -> Void, validate: () throws -> Void
    ) async throws {
        let lease = try selections.reserve()
        defer { try? lease.close() }
        guard recovery || !selections.hasSavedChoice else {
            throw AppFailure("A saved selection already exists. Restore it first.")
        }
        let original = try selections.recoverySnapshot()
        try await verify()
        try Task.checkCancellation()
        try validate()
        try selections.publishReplacement(target, replacing: original)
        try publish(target)
    }

    func recover(restore: @escaping @MainActor (ModelSelection, Bool) async throws -> Void) async throws {
        let lease = try selections.reserve()
        defer { try? lease.close() }
        try await restorePending(restore: restore)
    }

    private func restorePending(restore: @escaping @MainActor (ModelSelection, Bool) async throws -> Void) async throws {
        guard let pending = try selections.load().pending else { return }
        try await Task { @MainActor in
            try await restore(pending.previous, pending.wasOnline)
            try selections.restored()
            if pending.wasOnline { try publish(pending.previous) }
        }.value
    }
}
