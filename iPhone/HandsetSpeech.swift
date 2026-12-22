import Foundation
import os

@MainActor protocol VoiceOutput: AnyObject {
    var queued: Int { get }
    func play(_ data: Data) throws
}
extension DuplexAudio: VoiceOutput {}

/// Opportunistic synthesis. Opening the call never waits on model loading.
/// A failed renderer returns the playback position, never a second prompt.
@MainActor final class HandsetSpeech {
    private var playback: Task<Void, Never>?
    private var loading: Task<Void, Never>?
    private var offered = false
    private var enabled = false
    private var generation = UUID()
    private var receipt: SpeechReceipt?
    private(set) var handingBack = false
    private(set) var localAudio = false
    var busy: Bool { playback != nil }
    var hasReceipt: Bool { receipt != nil }
    var preparing: Bool { loading != nil }

    #if canImport(TensorPhonon)
    private(set) var voice: NativePhonon?
    private var healthy: Bool {
        let info = ProcessInfo.processInfo
        return !info.isLowPowerModeEnabled && [.nominal, .fair].contains(info.thermalState)
            && os_proc_available_memory() >= 256 * 1024 * 1024
    }
    #endif

    func prepare(_ action: LiveRequest.Action, allowed: Bool) {
        guard case .open(_, _, _, _, .phonon) = action, allowed else {
            enabled = false
            generation = UUID()
            loading?.cancel()
            #if canImport(TensorPhonon)
            if !busy { voice = nil }
            #endif
            return
        }
        enabled = true
        warm()
    }

    private func warm() {
        #if canImport(TensorPhonon)
        guard enabled, voice == nil, loading == nil, healthy,
              let folder = Bundle.main.url(forResource: "phonon-31m-en", withExtension: nil),
              let ticket = VoiceLoadReservations.shared.reserve(.phonon,
                observedMiB: Int(os_proc_available_memory() >> 20), authorized: enabled, constrained: !healthy)
        else { return }
        let owner = generation
        loading = Task {
            var loaded = await Task.detached(priority: .userInitiated) { try? NativePhonon(folder: folder) }.value
            if !Task.isCancelled, owner == generation, enabled, healthy {
                voice = loaded
                if loaded == nil { enabled = false }
            }
            // Native initialization is uninterruptible. Dispose stale results before
            // returning their reservation; a later session cannot borrow those bytes.
            loaded = nil
            VoiceLoadReservations.shared.finish(ticket)
            loading = nil
            if enabled, owner != generation { warm() }
        }
        #endif
    }

    func offer() -> String? {
        localAudio = false
        handingBack = false
        #if canImport(TensorPhonon)
        if !healthy { voice = nil }
        warm()
        offered = enabled && voice != nil && !busy
        #endif
        return offered ? SpeechRoute.capability : nil
    }

    func takeReceipt() -> SpeechReceipt? {
        defer { receipt = nil }
        return receipt
    }

    func receivedMacAudio() {
        localAudio = false
        handingBack = false
        offered = false
    }

    func play(_ text: String, id: UUID, on output: any VoiceOutput,
              canContinue: @escaping @MainActor () -> Bool = { true },
              finished: @escaping @MainActor (LiveFailure?) -> Void) throws {
        #if canImport(TensorPhonon)
        guard offered, !busy, receipt == nil, (1...512).contains(text.count) else {
            throw LiveFailure("Unexpected speech packet.")
        }
        playback = Task {
            var samples = 0
            var outputFailure: LiveFailure?
            defer {
                if !Task.isCancelled {
                    playback = nil
                    finished(outputFailure)
                }
            }
            do {
                guard healthy, let voice else { throw LiveFailure("Mac voice needed.") }
                try await voice.render(text) { @MainActor [self] data in
                    // Never wait for the speaker to drain before relinquishing
                    // the route. The queued samples buy time to restart on Mac.
                    while true {
                        try Task.checkCancellation()
                        guard healthy, canContinue() else { throw LiveFailure("Mac voice needed.") }
                        if output.queued < SpeechFlow.phoneBuffers { break }
                        try await Task.sleep(for: .milliseconds(12))
                    }
                    do { try output.play(data) }
                    catch {
                        outputFailure = LiveFailure("Your speaker is unavailable. Check your audio device and start again.")
                        throw error
                    }
                    samples += data.count / 2
                    localAudio = true
                }
                try Task.checkCancellation()
                receipt = SpeechReceipt(id: id, outcome: .complete)
            } catch {
                guard !Task.isCancelled, outputFailure == nil else { return }
                self.voice = nil
                offered = false
                handingBack = true
                receipt = SpeechReceipt(id: id, outcome: .resume(samples: samples))
            }
        }
        #else
        throw LiveFailure("This phone needs Mac audio.")
        #endif
    }

    func interrupt() {
        receipt = nil
        offered = false
        handingBack = false
        localAudio = false
        playback?.cancel()
        playback = nil
    }

    func close() {
        interrupt()
        enabled = false
        generation = UUID()
        loading?.cancel()
        #if canImport(TensorPhonon)
        voice = nil
        #endif
    }
}
