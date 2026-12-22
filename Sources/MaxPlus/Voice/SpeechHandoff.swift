import Foundation

/// One outstanding clause per turn. Polls can happen while the phone is
/// rendering, so a receipt is valid only after the clause was delivered.
struct SpeechHandoff {
    private enum State {
        case idle, queued(UUID), delivered(UUID, ContinuousClock.Instant), resolved(SpeechReceipt.Outcome)
    }
    private var state = State.idle

    mutating func queue() throws -> UUID {
        guard case .idle = state else { throw LiveFailure("Speech is already in progress.") }
        let id = UUID()
        state = .queued(id)
        return id
    }

    mutating func deliver(_ id: UUID, now: ContinuousClock.Instant = .now) throws {
        guard case .queued(id) = state else { throw LiveFailure("Unexpected speech delivery.") }
        state = .delivered(id, now.advanced(by: .seconds(35)))
    }

    mutating func poll(_ receipt: SpeechReceipt?, now: ContinuousClock.Instant = .now) throws {
        if case .delivered(_, let deadline) = state, now >= deadline {
            throw LiveFailure("Phone speech timed out. Start voice again.")
        }
        guard let receipt else { return }
        guard case .delivered(receipt.id, _) = state else { throw LiveFailure("Stale voice receipt.") }
        if case .resume(let count) = receipt.outcome, !(0...24 * 24000).contains(count) {
            throw LiveFailure("Invalid speech position.")
        }
        state = .resolved(receipt.outcome)
    }

    mutating func take() -> SpeechReceipt.Outcome? {
        guard case .resolved(let result) = state else { return nil }
        state = .idle
        return result
    }
}

/// The two renderers share the same seed, checkpoint, voice and 24 kHz PCM16
/// format. Discard the prefix already accepted by the player, across packets.
@MainActor final class SpeechCursor {
    private var remaining: Int
    private(set) var accepted: Int
    init(samples: Int) {
        accepted = samples
        remaining = samples * 2
    }
    func forward(_ data: Data, to sink: SpeechSink) async throws {
        let skip = min(remaining, data.count)
        remaining -= skip
        if skip < data.count {
            try await sink(data.dropFirst(skip))
            accepted += (data.count - skip) / 2
        }
    }
    func finish() throws {
        guard remaining == 0 else { throw LiveFailure("The voice changed during playback. Please try again.") }
    }
}

/// A failed native worker gets one fallback per call. A downstream rejection
/// (permission loss, stale turn or interruption) must never launch more work.
@MainActor final class MacSpeechRecovery: LiveSpeech {
    private var worker: any LiveSpeech
    private var fallback: (() throws -> any LiveSpeech)?
    private var closed = false
    var usingFallback: Bool { fallback == nil }

    init(make: @escaping (Bool) throws -> any LiveSpeech) throws {
        do {
            worker = try make(true)
            fallback = { try make(false) }
        } catch {
            worker = try make(false)
        }
    }

    func close() {
        closed = true
        worker.close()
    }

    func render(_ text: String, sink: @escaping SpeechSink) async throws {
        guard !closed else { throw CancellationError() }
        let progress = SpeechCursor(samples: 0)
        var rejected = false
        do {
            try await worker.render(text) { data in
                do { try await progress.forward(data, to: sink) }
                catch { rejected = true; throw error }
            }
        } catch {
            guard !closed, !Task.isCancelled, !rejected, !(error is CancellationError),
                  let fallback else { throw error }
            worker.close()
            self.fallback = nil
            worker = try fallback()
            let retry = SpeechCursor(samples: progress.accepted)
            try await worker.render(text) { data in try await retry.forward(data, to: sink) }
            try retry.finish()
        }
    }
}
