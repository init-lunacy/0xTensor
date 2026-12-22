import Foundation

/// Placement changes only at turn boundaries. Missing timing data remains
/// unknown. The paired device can always decline an offered workload.
struct VoicePlacement: Equatable, Sendable {
    enum Goal: String, CaseIterable, Sendable {
        case automatic = "Automatic"
        case responsive = "Faster responses"
        case conserve = "Save iPhone power"
        case mac = "Mac only"
        static let preference = "voice.placement.goal"
        static var selected: Self {
            Self(rawValue: UserDefaults.standard.string(forKey: preference) ?? "") ?? .automatic
        }
    }

    struct Timing {
        private var values: [Double] = []
        mutating func record(seconds: Double, bytes: Int) {
            guard seconds.isFinite, seconds > 0, (8000...3_840_000).contains(bytes) else { return }
            values = Array((values + [seconds * 32000 / Double(bytes)]).suffix(7))
        }
        var median: Double? { values.count >= 3 ? values.sorted()[values.count / 2] : nil }
    }

    let input, output: Bool
    var label: String {
        switch (input, output) {
        case (true, true): "iPhone listens and speaks"
        case (true, false): "iPhone listens · Mac speaks"
        case (false, true): "Mac listens · iPhone speaks"
        case (false, false): "Mac listens and speaks"
        }
    }

    static func choose(goal: Goal, headroomMiB: Int, constrained: Bool, macPressure: Bool,
                       nano: Bool, phonon: Bool, nanoLoaded: Bool = false,
                       phoneRTF: Double? = nil, macRTF: Double? = nil) -> Self {
        guard !constrained, goal != .mac, goal != .conserve || macPressure else {
            return Self(input: false, output: false)
        }
        // Reserve for a cold model load. Once loaded, each worker applies
        // its own lower running floor and rechecks before allocating.
        let speak = phonon && headroomMiB >= 768
        // A resident decoder has already spent its share of the headroom.
        var listen = nano && (nanoLoaded || headroomMiB >= (speak ? 2568 : 1800))
        if let phoneRTF, let macRTF, phoneRTF.isFinite, macRTF.isFinite, phoneRTF > 0, macRTF > 0 {
            let margin = goal == .responsive ? 1.05 : macPressure ? 1.4 : 1.15
            if phoneRTF > macRTF * margin { listen = false }
        }
        return Self(input: listen, output: speak)
    }
}

#if os(iOS)
import os
extension VoicePlacement {
    @MainActor static func current(goal: Goal, macPressure: Bool, nano: Bool, phonon: Bool, nanoLoaded: Bool = false,
                        phoneRTF: Double? = nil, macRTF: Double? = nil) -> Self {
        let system = ProcessInfo.processInfo
        let constrained = system.isLowPowerModeEnabled || ![.nominal, .fair].contains(system.thermalState)
        let proposed = choose(goal: goal, headroomMiB: VoiceLoadReservations.shared.availableMiB(observed: Int(os_proc_available_memory() >> 20)),
                      constrained: constrained, macPressure: macPressure, nano: nano, phonon: phonon, nanoLoaded: nanoLoaded,
                      phoneRTF: phoneRTF, macRTF: macRTF)
        guard !constrained, goal != .mac, goal != .conserve || macPressure else { return proposed }
        // A granted cold load already owns its reservation. Do not cancel it merely
        // because the next idle poll sees those bytes deducted from headroom.
        return Self(input: proposed.input || nano && VoiceLoadReservations.shared.isPending(.nano),
                    output: proposed.output || phonon && VoiceLoadReservations.shared.isPending(.phonon))
    }
}
#endif

/// One device-local admission owner for cold voice loads. Observed headroom already
/// includes resident allocations; only unfinished loads reserve additional bytes.
@MainActor final class VoiceLoadReservations {
    static let shared = VoiceLoadReservations()
    enum Worker: Sendable { case nano, phonon
        var estimateMiB: Int { self == .nano ? 1800 : 768 }
    }
    struct Ticket: Equatable, Sendable {
        let worker: Worker
        let generation: UUID
    }
    private var pending: [Worker: Ticket] = [:]
    func isPending(_ worker: Worker) -> Bool { pending[worker] != nil }
    var pendingMiB: Int { pending.keys.reduce(0) { $0 + $1.estimateMiB } }
    func availableMiB(observed: Int) -> Int { max(0, observed - pendingMiB) }
    func reserve(_ worker: Worker, observedMiB: Int, authorized: Bool, constrained: Bool) -> Ticket? {
        guard authorized, !constrained, pending[worker] == nil,
              availableMiB(observed: observedMiB) >= worker.estimateMiB else { return nil }
        let ticket = Ticket(worker: worker, generation: UUID())
        pending[worker] = ticket
        return ticket
    }
    /// Call only after publishing a resident worker or disposing a failed/stale load.
    /// Cancellation alone cannot return a reservation while native loading continues.
    func finish(_ ticket: Ticket) {
        guard pending[ticket.worker] == ticket else { return }
        pending[ticket.worker] = nil
    }
}
