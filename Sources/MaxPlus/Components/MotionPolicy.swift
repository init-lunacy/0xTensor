import AppKit
import OSLog
import SwiftUI

/// Direct manipulation uses SwiftUI's display-synchronized animations. Budget
/// only the procedural drawing clocks. A short handoff takes priority over a loop.
struct MotionBudget: Equatable {
    var refresh = 60
    var constrained = false
    var generating = false

    func interval(compact: Bool, transitioning: Bool) -> TimeInterval {
        let limit: Int
        if constrained {
            limit = transitioning ? 30 : 12
        } else if transitioning {
            limit = generating ? 60 : 120
        } else {
            // While Metal is generating, use a lower cadence for continuous
            // dot motion. Keep the short handoff and all direct manipulation fluid.
            limit = generating ? (compact ? 8 : 16) : (compact ? 12 : 24)
        }
        return 1 / Double(max(1, min(refresh, limit)))
    }

    @MainActor static var current: Self {
        let system = ProcessInfo.processInfo
        return Self(
            refresh: NSScreen.main?.maximumFramesPerSecond ?? 60,
            constrained: system.isLowPowerModeEnabled
                || system.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue)
    }
}

extension EnvironmentValues {
    @Entry var motionBudget = MotionBudget()
}

struct MotionMonitor: ViewModifier {
    @State private var budget = MotionBudget.current
    func body(content: Content) -> some View {
        content.environment(\.motionBudget, budget)
            .onReceive(
                NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)
            ) { _ in budget = .current }
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) {
                _ in budget = .current
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeScreenNotification)) {
                _ in budget = .current
            }
    }
}

/// Content-free Instruments events. Never start an idle frame timer for diagnostics.
enum MotionTrace {
    static let signpost = OSSignposter(subsystem: "io.github.init-lunacy.0xtensor", category: "Motion")
    static func event(_ name: StaticString) {
        if signpost.isEnabled { signpost.emitEvent(name) }
    }
}
