#if canImport(TensorPhonon)
import Foundation
import TensorPhonon

/// One actor per call. The consumer pulls audio at playback speed. Closing
/// the iterator joins Phonon's bounded workers off the UI thread.
actor NativePhonon {
    private final class Handle {
        let pointer: OpaquePointer
        init(_ path: String) throws {
            guard let pointer = tensor_voice_load(path) else { throw Failure.unavailable }
            self.pointer = pointer
        }
        deinit { tensor_voice_free(pointer) }
    }
    enum Failure: Error { case unavailable, invalid, busy }
    private let model: Handle
    private var rendering = false

    init(folder: URL) throws {
        model = try Handle(folder.path)
    }

    func render(_ text: String, sink: @Sendable (Data) async throws -> Void) async throws {
        try Task.checkCancellation()
        guard !rendering else { throw Failure.busy }
        let voice = model.pointer
        guard !text.utf8.contains(0), (1...2048).contains(text.utf8.count),
              tensor_voice_start(voice, text) else { throw Failure.invalid }
        rendering = true
        defer { tensor_voice_stop(voice); rendering = false }
        var total = 0
        var pending = Data()
        // The phone plays locally. The Mac also serves Wi-Fi clients, so it
        // starts with more runway for network jitter and memory stalls.
        #if os(iOS)
        var target = 3840  // 80 ms of 24 kHz mono PCM16
        #else
        var target = 11520 // 240 ms
        #endif
        while true {
            try Task.checkCancellation()
            var samples: UnsafePointer<Int16>?
            let count = Int(tensor_voice_next(voice, &samples))
            if count == 0 { break }
            guard count > 0, let samples, total + count <= 24 * 24000 else { throw Failure.invalid }
            total += count
            pending.append(Data(bytes: samples, count: count * 2))
            if pending.count >= target {
                try Task.checkCancellation()
                try await sink(pending)
                pending = Data()
                target = 11520
            }
        }
        guard total > 0 else { throw Failure.invalid }
        try Task.checkCancellation()
        if !pending.isEmpty { try await sink(pending) }
    }
}
#endif
