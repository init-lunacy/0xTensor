import Foundation
import SwiftUI
import Testing

@testable import MaxPlus

@Test func precisionBloomIsTheDefaultAcrossScenes() {
    let ui = InterfaceTheme()
    #expect(ui.choices == InterfaceChoices())
    #expect(ui.choices.accent == .graphite)
    #expect(ui.accent == InterfaceTheme.ink)
    #expect(ui.onAccent == InterfaceTheme.canvas)
    #expect(ui.corner(.control) == 5)
    #expect(ui.corner(.card) == 8)
    #expect(ui.corner(.composer) == 10)
    #expect(ui.corner(.presence) == 6)
    #expect(ui.layout.railRow == 28)
    #expect(ui.layout.send == 29)
    #expect(ui.type.input == 15)
    #expect(ui.motion.panelDuration == 0.18)
    #expect(ui.motion.touch != nil)
    #expect(ui.motion.petalTurn != nil)
}

@Test func earlierPreferencesRemainAvailable() {
    let legacy = InterfaceTheme(.init(accent: .iris, corners: .original))
    #expect(legacy.corner(.control) == 9)
    #expect(legacy.corner(.card) == 14)
    #expect(legacy.corner(.composer) == 22)
    #expect(legacy.corner(.presence) == 23)
    #expect(legacy.send == .indigo)
    #expect(legacy.accent != InterfaceTheme().accent)
}

@MainActor @Test func sidebarDimensionsStayWithinTheWorkspace() {
    #expect(RailDivider.bounded(.nan) == 222)
    #expect(RailDivider.bounded(-100) == 192)
    #expect(RailDivider.bounded(230) == 230)
    #expect(RailDivider.bounded(800) == 296)
}

@Test func interfaceCustomizationIsScopedAndIndependent() {
    let original = InterfaceTheme()
    let compact = InterfaceTheme(
        .init(accent: .ocean, density: .compact, corners: .crisp, motion: .brisk))
    let roomy = InterfaceTheme(.init(density: .roomy, corners: .soft))
    #expect(compact.accent != original.accent)
    #expect(compact.send == compact.accent)
    #expect(compact.layout.field < original.layout.field)
    #expect(roomy.layout.railRow > original.layout.railRow)
    #expect(compact.motion.panelDuration < original.motion.panelDuration)
    #expect(roomy.motion == original.motion)
    for role in InterfaceTheme.Corner.allCases {
        #expect(compact.corner(role) < original.corner(role))
        #expect(original.corner(role) < roomy.corner(role))
    }
    #expect(InterfaceTheme() == original)
}

@Test func reducedMotionWinsOverEverySpeedAndStopsNonAnimationEffects() {
    for choice in InterfaceChoices.Motion.allCases {
        let motion = InterfaceTheme(.init(motion: choice), reduceMotion: true).motion
        #expect(motion.reduced)
        #expect(motion.panelDuration == 0)
        #expect(motion.chipOffset == 0)
        #expect(motion.selection == nil)
        #expect(motion.petalTurn == nil)
        #expect(motion.petalOpen == nil)
        #expect(motion.petalHover == nil)
        #expect(motion.suggestion(visible: false, index: 0, count: 4) == nil)
        #expect(motion.widgetItem(2) == nil)
        #expect(motion.widgetAssembly == nil)
        #expect(motion.travel == nil)
        #expect(motion.touch == nil)
        #expect(motion.reveal == nil)
    }
    #expect(InterfaceTheme(.init(motion: .reduced)).motion.reduced)
}

@Test func presenceUsesTheEngineWhenIdleAndSuppressesCancelledOperations() {
    let cancelled = PresenceActivity(id: UUID(), category: .catalog, progress: 0.3, outcome: .cancelled)
    for state in EngineStatus.State.allCases {
        let signal = PresenceSignal(state: .idle, activity: nil, engine: state, locked: false)
        #expect(signal.label == state.label)
        #expect(signal.symbol == state.symbol)
        #expect(signal.animates == state.busy)
        #expect(signal.showsPanel == (state.busy || state == .failed))
        #expect(
            signal == PresenceSignal(state: .idle, activity: cancelled, engine: state, locked: false))
    }
}

@Test func publicActivitySurfacesAgreeThroughEveryOutcomeAndLock() {
    for category in PresenceCategory.allCases {
        var item = PresenceActivity(id: UUID(), category: category, progress: 0.3)
        for outcome in [nil, .succeeded, .failed, .cancelled] as [PresenceOutcome?] {
            item.outcome = outcome
            let publicSignal = PresenceSignal(
                state: .idle, activity: item, engine: .stopped, locked: false)
            #expect(publicSignal.progress == (outcome == nil ? 0.3 : nil))
            #expect(publicSignal.animates == (outcome == nil))
            #expect(publicSignal.showsPanel == (outcome != .cancelled))
            if outcome != .cancelled {
                #expect(publicSignal.label == item.label)
                #expect(publicSignal.symbol == item.symbol)
                #expect(item.notificationBody.hasPrefix(publicSignal.label))
            }
            for activity in PresenceState.allCases {
                let locked = PresenceSignal(
                    state: activity, activity: item, engine: .failed, locked: true)
                #expect(locked.label == "Locked")
                #expect(locked.symbol == "lock.fill")
                #expect(!locked.animates && !locked.showsPanel && locked.progress == nil)
            }
        }
    }
    #expect(!PresenceSignal(state: .voice, activity: nil, engine: .ready, locked: false).showsPanel)
    #expect(PresenceSignal(state: .listening, activity: nil, engine: .ready, locked: false).showsPanel)
}

@MainActor @Test func primaryButtonTextHasContrastInBothAppearances() throws {
    func luminance(_ color: Color) throws -> CGFloat {
        let rgb = try #require(NSColor(color).usingColorSpace(.sRGB))
        func channel(_ x: CGFloat) -> CGFloat { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(rgb.redComponent) + 0.7152 * channel(rgb.greenComponent)
            + 0.0722 * channel(rgb.blueComponent)
    }
    for name in [NSAppearance.Name.aqua, .darkAqua] {
        let appearance = try #require(NSAppearance(named: name))
        for accent in InterfaceChoices.Accent.allCases {
            let ui = InterfaceTheme(.init(accent: accent))
            var samples: Result<(CGFloat, CGFloat), Error>?
            appearance.performAsCurrentDrawingAppearance {
                samples = Result { try (luminance(ui.accent), luminance(ui.onAccent)) }
            }
            let (fill, text) = try #require(samples).get()
            #expect((max(fill, text) + 0.05) / (min(fill, text) + 0.05) >= 4.5, "\(accent) in \(name)")
        }
    }
}
