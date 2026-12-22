import AVFoundation
import Accelerate
import Synchronization

/// The existing dictation tap writes one scalar for the current session. No extra audio
/// device, audio history, UI queue hops or allocations on the real-time thread.
final class VoiceLevel: Sendable {
    private let bits = Atomic<UInt32>(0)

    func measure(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0, let samples = buffer.floatChannelData?[0] else { return }
        var rms: Float = 0
        vDSP_rmsqv(samples, vDSP_Stride(buffer.stride), &rms, vDSP_Length(buffer.frameLength))
        bits.store(rms.bitPattern, ordering: .relaxed)
    }

    var value: Double {
        let rms = Float(bitPattern: bits.load(ordering: .relaxed))
        guard rms.isFinite, rms > 0 else { return 0 }
        return Self.scaled(decibels: 20 * log10(rms))
    }

    static func scaled(decibels: Float) -> Double {
        guard decibels.isFinite else { return 0 }
        return min(1, max(0, (Double(decibels) + 54) / 48))
    }
}
