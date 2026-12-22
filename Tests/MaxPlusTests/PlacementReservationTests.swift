import Foundation
import Testing
@testable import MaxPlus

@Test @MainActor func voiceLoadsShareOneAdmissionBudget() throws {
    let owner = VoiceLoadReservations()
    let speaker = try #require(owner.reserve(.phonon, observedMiB: 2567, authorized: true, constrained: false))
    #expect(owner.pendingMiB == 768)
    #expect(owner.reserve(.nano, observedMiB: 2567, authorized: true, constrained: false) == nil)
    let input = try #require(owner.reserve(.nano, observedMiB: 2568, authorized: true, constrained: false))
    #expect(owner.pendingMiB == 2568)
    #expect(owner.availableMiB(observed: 1000) == 0)
    owner.finish(input)
    owner.finish(speaker)
    #expect(owner.pendingMiB == 0)
}

@Test @MainActor func duplicateWarmupsCannotStartAnotherLoad() throws {
    let owner = VoiceLoadReservations()
    let first = try #require(owner.reserve(.nano, observedMiB: 6000, authorized: true, constrained: false))
    #expect(owner.isPending(.nano))
    #expect(owner.reserve(.nano, observedMiB: 6000, authorized: true, constrained: false) == nil)
    #expect(owner.pendingMiB == 1800)
    // No cancellation release exists: unfinished native work retains the full estimate.
    #expect(owner.availableMiB(observed: 2000) == 200)
    owner.finish(first)
    #expect(!owner.isPending(.nano))
}

@Test @MainActor func staleCompletionCannotReleaseNewLoadGeneration() throws {
    let owner = VoiceLoadReservations()
    let old = try #require(owner.reserve(.phonon, observedMiB: 3000, authorized: true, constrained: false))
    owner.finish(old)
    let new = try #require(owner.reserve(.phonon, observedMiB: 3000, authorized: true, constrained: false))
    #expect(new != old)
    owner.finish(old)
    #expect(owner.pendingMiB == 768)
    owner.finish(new)
    #expect(owner.pendingMiB == 0)
}

@Test @MainActor func residentCompletionNeverAddsResidentBytesBackToObservedHeadroom() throws {
    let owner = VoiceLoadReservations()
    let ticket = try #require(owner.reserve(.nano, observedMiB: 3000, authorized: true, constrained: false))
    owner.finish(ticket)
    // The operating system now observes 900 MiB free after native allocation.
    #expect(owner.availableMiB(observed: 900) == 900)
    #expect(owner.reserve(.nano, observedMiB: 900, authorized: true, constrained: false) == nil)
    owner.finish(ticket)
    #expect(owner.availableMiB(observed: 900) == 900)
}

@Test @MainActor func permissionPowerThermalsAndUnknownHeadroomDenyLoads() {
    let owner = VoiceLoadReservations()
    #expect(owner.reserve(.nano, observedMiB: 5000, authorized: false, constrained: false) == nil)
    #expect(owner.reserve(.phonon, observedMiB: 5000, authorized: true, constrained: true) == nil)
    #expect(owner.reserve(.phonon, observedMiB: 0, authorized: true, constrained: false) == nil)
    #expect(owner.reserve(.nano, observedMiB: -1, authorized: true, constrained: false) == nil)
    #expect(owner.pendingMiB == 0)
}

@Test @MainActor func cancelledNativeLoadKeepsReservationUntilItsDelayedResultIsDisposed() async throws {
    let owner = VoiceLoadReservations()
    let ticket = try #require(owner.reserve(.phonon, observedMiB: 2000, authorized: true, constrained: false))
    let (completion, signal) = AsyncStream<Void>.makeStream()
    var disposed = false
    let loading = Task { @MainActor in
        // Simulate an uninterruptible native initializer without loading a model.
        await Task.detached {
            for await _ in completion { break }
        }.value
        if Task.isCancelled { disposed = true }
        owner.finish(ticket)
    }
    loading.cancel()
    #expect(owner.pendingMiB == 768)
    #expect(owner.reserve(.nano, observedMiB: 2500, authorized: true, constrained: false) == nil)
    signal.yield(())
    signal.finish()
    await loading.value
    #expect(disposed)
    #expect(owner.pendingMiB == 0)
    #expect(owner.reserve(.nano, observedMiB: 2500, authorized: true, constrained: false) != nil)
}
