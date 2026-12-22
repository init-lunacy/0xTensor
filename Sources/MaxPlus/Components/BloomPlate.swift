import SwiftUI

/// Shared by SwiftUI, the menu-bar template and the standalone icon compiler.
/// A 168-unit diameter, positive Y down, angles clockwise from twelve o'clock.
struct BloomPlate: Sendable {
    static let count = 10
    static let pitch = 2 * Double.pi / Double(count)
    static let radius = 84.0
    static let indices = 0..<count

    static func angle(_ index: Int) -> Double { Double(index) * pitch }

    // Widen the aperture and gutters at small sizes so adjacent petals can't fuse.
    static let micro = BloomPlate(root: 20, width: 0.205)
    static let compact = BloomPlate(root: 16, width: 0.242)
    static let display = BloomPlate(root: 12, width: 0.282)

    static func at(_ diameter: CGFloat) -> Self {
        if diameter < 23 { return micro }
        if diameter < 64 { return compact }
        return display
    }

    let outline: Path
    let fold: Path
    let root: Double
    private let width: Double

    private static func twist(_ t: Double) -> Double { 0.43 * t - 0.26 }
    private static func envelope(_ t: Double) -> Double {
        pow(max(0, sin(t * .pi)), 0.38)
    }
    private static func crease(_ t: Double) -> Double { 0.57 - 0.76 * t }

    private init(root: Double, width: Double) {
        self.root = root
        self.width = width
        func point(_ t: Double, _ side: Double) -> CGPoint {
            let r = root + (Self.radius - root) * t
            let angle = Self.twist(t) + side * width * Self.envelope(t)
            return CGPoint(x: r * sin(angle), y: -r * cos(angle))
        }
        var contour = Path()
        var crease = Path()
        contour.move(to: point(0, 0))
        crease.move(to: point(0, 0))
        let samples = root == 12 ? 120 : 32
        for index in 1...samples {
            let t = Double(index) / Double(samples)
            contour.addLine(to: point(t, -1))
            crease.addLine(to: point(t, Self.crease(t)))
        }
        for index in (0..<samples).reversed() {
            contour.addLine(to: point(Double(index) / Double(samples), 1))
        }
        contour.closeSubpath()
        outline = contour
        fold = crease
    }

    /// The screen is clipped to a single petal by the renderer. Never rebuilt per frame.
    static let screen: Path = {
        let plate = display
        var marks = Path()
        let step = 1.25
        for row in 9...68 {
            for col in -16...30 {
                let x = Double(col) * step
                let y = Double(row) * step
                let t = (hypot(x, y) - plate.root) / (radius - plate.root)
                guard t > 0 && t < 1 else { continue }
                let u = (atan2(x, y) - twist(t)) / (plate.width * envelope(t))
                guard abs(u) < 1.04 else { continue }
                let delta = u - crease(t)
                let shadow =
                    delta < 0 ? 0.15 + 0.67 * pow(max(0, 1 + delta * 0.7), 2) : 0.04 + 0.5 * delta
                let density = min(1, shadow + 0.34 * (1 - t) - 0.08 * t)
                guard density > OrderedScreen.threshold(col, row) + 0.5 / 16 else { continue }
                let side = 0.82 + 0.38 * density
                marks.addRect(CGRect(x: x - side / 2, y: -y - side / 2, width: side, height: side))
            }
        }
        return marks
    }()

    static func hinge(index: Int, turn: Double, root: Double) -> CGAffineTransform {
        let lift = sin(angle(index) + 2 * .pi * turn) * sin(.pi * turn)
        return CGAffineTransform(translationX: 0, y: -root)
            .scaledBy(x: 1 - 0.085 * lift, y: 1 + 0.055 * lift)
            .translatedBy(x: 0, y: root)
    }

    static func opacity(_ amount: Double) -> Double { 0.29 + 0.71 * amount }

    static func sweep(_ i: Int, phase: Double) -> Double {
        pow(max(0, cos(angle(i) - 2 * .pi * phase)), 3)
    }
}

enum OrderedScreen {
    static let bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
    static func threshold(_ col: Int, _ row: Int) -> Double {
        Double(bayer[(row & 3) * 4 + (col & 3)]) / 16
    }
}
