import SwiftUI
import Testing

@testable import MaxPlus

@Test func bloomHasOneClockwiseSilhouetteAtAllOpticalSizes() {
    #expect(BloomPlate.count == 10)
    #expect(abs(BloomPlate.pitch - .pi / 5) < 0.000001)
    for size: CGFloat in [13, 14, 16, 18, 22, 28, 42, 96, 196] {
        let plate = BloomPlate.at(size)
        let path = plate.outline
        #expect(!path.contains(.zero))
        #expect(path.contains(CGPoint(x: -4, y: -32)))
        #expect(path.contains(CGPoint(x: 8, y: -74)))
        // Even the widest lobe must leave an open gutter before its neighbor.
        for y in stride(from: 24.0, through: 72, by: 4) {
            let a = 0.43 * (y - plate.root) / (BloomPlate.radius - plate.root) - 0.26
            let gap = a + .pi / 10
            #expect(!path.contains(CGPoint(x: y * sin(gap), y: -y * cos(gap))))
        }
        for i in BloomPlate.indices {
            let endpoint = BloomPlate.hinge(index: i, turn: 1, root: plate.root)
            #expect(abs(endpoint.a - 1) < 0.000001 && abs(endpoint.d - 1) < 0.000001)
            #expect(BloomPlate.sweep(i, phase: Double(i) / 10) > 0.999)
        }
    }
}

@Test func readyBloomNeverReplacesAnImportantStatus() {
    for phase in EngineStatus.State.allCases {
        for state in PresenceState.allCases {
            let visible = PresenceSignal(state: state, activity: nil, engine: phase, locked: false)
            #expect(visible.ready == (phase == .ready && state == .idle))
            let locked = PresenceSignal(state: state, activity: nil, engine: phase, locked: true)
            #expect(!locked.ready && !locked.animates && locked.symbol == "lock.fill")
        }
    }
}
