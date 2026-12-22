import Foundation
import os
#if canImport(TensorNano)
import TensorNano
#endif

/// All local decodes share one serialized Core ML session and one cold-load task.
actor PhoneNano {
    static let shared = PhoneNano()
    static var installed: Bool {
        #if canImport(TensorNano)
        Bundle.main.url(forResource: "TranscribeNano", withExtension: nil) != nil
        #else
        false
        #endif
    }
    static var available: Bool {
        installed && !ProcessInfo.processInfo.isLowPowerModeEnabled &&
            [.nominal, .fair].contains(ProcessInfo.processInfo.thermalState) &&
            os_proc_available_memory() > 512 << 20
    }
    #if canImport(TensorNano)
    private var decoder: NanoDecoder?
    private var eviction: Task<Void, Never>?
    private var preparation: Task<Void, Error>?
    private var generation = UUID()
    #endif

    func release() async {
        #if canImport(TensorNano)
        generation = UUID()
        preparation?.cancel()
        // The loader retains its reservation until any uninterruptible native load exits.
        eviction?.cancel()
        eviction = nil
        decoder = nil
        #endif
    }

    private func prepare(authorized: @escaping @MainActor @Sendable () -> Bool) async throws {
        #if canImport(TensorNano)
        guard await authorized() else { throw CancellationError() }
        guard Self.available else {
            await release()
            throw LiveFailure("Nano needs available memory and power.")
        }
        if let preparation {
            try await preparation.value
        } else if decoder == nil {
            let owner = generation
            let task = Task {
                guard let folder = Bundle.main.url(forResource: "TranscribeNano", withExtension: nil),
                      let ticket = await VoiceLoadReservations.shared.reserve(.nano,
                        observedMiB: Int(os_proc_available_memory() >> 20), authorized: await authorized(), constrained: !Self.available)
                else { throw LiveFailure("Nano needs more available memory or power.") }
                do {
                    // Keep the candidate scoped before returning the pending reservation.
                    do {
                        try Task.checkCancellation()
                        guard owner == self.generation, Self.available, await authorized() else { throw CancellationError() }
                        let loaded = try NanoDecoder(directory: folder)
                        try Task.checkCancellation()
                        guard owner == self.generation, Self.available, await authorized() else { throw CancellationError() }
                        self.decoder = loaded
                    }
                    await VoiceLoadReservations.shared.finish(ticket)
                } catch {
                    await VoiceLoadReservations.shared.finish(ticket)
                    throw error
                }
            }
            preparation = task
            do {
                try await task.value
                preparation = nil
            } catch {
                preparation = nil
                throw error
            }
        }
        try Task.checkCancellation()
        guard decoder != nil, Self.available, await authorized() else { throw LiveFailure("iPhone speech is unavailable.") }
        eviction?.cancel()
        eviction = Task {
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            await release()
        }
        #else
        throw LiveFailure("iPhone speech is unavailable.")
        #endif
    }
    func warm(authorized: @escaping @MainActor @Sendable () -> Bool) async {
        try? await prepare(authorized: authorized)
    }
    func transcript(_ bytes: Data, authorized: @escaping @MainActor @Sendable () -> Bool) async throws -> String {
        #if canImport(TensorNano)
        try Task.checkCancellation()
        try await prepare(authorized: authorized)
        if await authorized(), Self.available, let decoder {
            let text = try decoder.transcribe(bytes)
            try Task.checkCancellation()
            guard await authorized() else { throw CancellationError() }
            return text
        }
        #endif
        throw LiveFailure("iPhone speech is unavailable.")
    }
}
