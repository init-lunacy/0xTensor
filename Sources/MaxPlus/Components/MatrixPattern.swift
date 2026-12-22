import Foundation

/// Each motif describes an operation, never a percentage inferred from elapsed time.
enum MatrixMotif: String, CaseIterable, Sendable {
    case thinking, search, reading, code, image, memory, tool, chart, optimizing, loading, voice
    case download, success, settled, interrupted

    var cycles: Bool {
        switch self {
        case .success, .settled, .interrupted, .download: false
        default: true
        }
    }
}

/// A shared screen lets unrelated stages interpolate in place, even when interrupted.
/// Frames have eight ink levels. No drawing, random state or service work in the sampler.
struct MatrixPattern: Sendable, Equatable {
    static let width = 25, height = 13
    private(set) var levels = [UInt8](repeating: 0, count: width * height)

    static func unit(_ x: Double) -> Double { x.isFinite ? min(1, max(0, x)) : 0 }
    static func ease(_ x: Double) -> Double {
        let v = unit(x)
        return v * v * (3 - 2 * v)
    }
    static func threshold(_ col: Int, _ row: Int) -> Double {
        OrderedScreen.threshold(col, row)
    }

    init(_ motif: MatrixMotif, phase: Double, value: Double = 0) {
        let t = phase.isFinite && motif.cycles ? phase - floor(phase) : 0
        if motif == .thinking || motif == .settled {
            let size: ThinkingPattern.Size = motif == .thinking ? .inline : .settled
            ThinkingPattern.sample(size: size, phase: t) { col, row, level in
                let y = row + (Self.height - size.rows) / 2
                let x = col + (Self.width - size.columns) / 2
                levels[y * Self.width + x] = UInt8(level)
            }
            return
        }
        let angle = t * 2 * Double.pi
        let amount = Self.unit(value)
        for j in 0..<Self.height {
            for i in 0..<Self.width {
                let x = Double(i - 12)
                let y = Double(j - 6)
                let ink = Self.intensity(motif, x, y, angle, amount)
                levels[j * Self.width + i] = UInt8(7 * Self.unit(ink) + Self.threshold(i, j))
            }
        }
    }

    mutating func transition(from source: Self, fraction: Double) {
        guard fraction < 1 else { return }
        for k in levels.indices {
            let i = k % Self.width
            let j = k / Self.width
            let delay = 0.23 * Double(i) / 24 + 0.09 * Self.threshold(i, j)
            let weight = Self.ease((fraction - delay) / 0.68)
            let old = Double(source.levels[k])
            levels[k] = UInt8((old + (Double(levels[k]) - old) * weight).rounded())
        }
    }

    private static func intensity(
        _ motif: MatrixMotif, _ x: Double, _ y: Double,
        _ a: Double, _ value: Double
    ) -> Double {
        let u = abs(x)
        let v = abs(y)
        switch motif {
        case .search:
            let d = hypot(x, y)
            let lon = atan2(x * 0.946 - y * 0.324, sqrt(max(0, 30.25 - d * d)))
            let lat = y * 0.946 + x * 0.324
            let grid = max(cos(8 * lon - 3 * a), cos(lat * 2.24))
            return max(1.12 - abs(d - 5.5) * 1.25, (0.1 + 0.86 * ease(grid + 0.12)) * ease(5.6 - d))
        case .reading:
            let line = -5.4 * cos(a)
            let end = [7, 4, 8, 6, 2][min(4, max(0, Int((y + 4) / 2)))]
            let ink = v <= 4 && Int(y) % 2 == 0 && (x == -8 || (x >= -6 && x <= Double(end)))
            return max(ink ? (y < line ? 0.93 : 0.41) : 0, u <= 10 ? 0.98 - abs(y - line) : 0)
        case .code:
            let spread = 6 + 1.6 * cos(a)
            let bracket = 1.25 - abs(u + v - spread)
            return u < 1 && v < 4 ? 0.52 + 0.48 * cos(3 * a) : v <= 3 ? bracket : 0
        case .image:
            guard u <= 8 && v <= 5 else { return 0 }
            let edge = u == 8 || v == 5
            let ridge = min(abs(x + 3), abs(x - 3) - 2) - 1
            let pixel = y >= ridge || hypot(x + 4, y + 2) <= 1 ? 0.68 : 0.09
            return max(edge ? 0.9 : pixel, 1.25 - abs(y + 5 * cos(a)))
        case .optimizing:
            let spacing = 1.3 + 0.7 * (1 - value)
            let lane = 2.2 + spacing * (1 + cos(a + 0.5 * y))
            let drift = 0.7 * sin(2 * a + 0.4 * x)
            let distance = min(abs(u - lane), abs(u - lane * 0.35))
            let row = abs((y + drift).remainder(dividingBy: 3))
            return max(0, 1.2 - distance) * max(0, 1.15 - row) * (1 - 0.055 * v)
        case .memory:
            let fold = 0.5 + 0.5 * cos(a)
            let d = hypot(x, y)
            let angle = atan2(y, x)
            let orbit = 3 + fold * (2.5 + 0.9 * cos(angle * 3))
            let spoke = cos(6 * angle - a)
            let ring = (1.5 - min(1.5, abs(d - orbit))) * (0.2 + 0.8 * pow(max(0, spoke), 2))
            return max(1.25 - d * 0.6, ring)
        case .tool:
            let d = hypot(x, y)
            let teeth = cos(8 * atan2(y, x) - 2 * a)
            return max(1.3 - d, 1.35 - abs(d - 4.0 - 0.76 * teeth))
        case .chart:
            guard u <= 9, y <= 5 else { return 0 }
            let column = Int(x + 10) / 4
            guard Int(x + 10) % 4 != 0 else { return 0 }
            let rise = 0.68 + 0.32 * cos(a - Double(column) * 0.91)
            let h = [4.0, 7, 6, 11, 9][column] * rise
            return ease(h + y - 5) * (0.46 + 0.54 * unit((6 - y) / h))
        case .loading:
            guard u < 8, v < 6 else { return 0 }
            let sweep = 7.5 * sin(a)
            let depth = abs(y + 0.27 * x)
            return max(0.12, (1 - depth / 8) * (1.2 - abs(sweep - x) * 0.19))
        case .download:
            guard u <= 9, v <= 3 else { return 0 }
            let index = (x + 9) * 7 + (3 - y)
            return unit(value * 133 - index)
        case .voice:
            let height = 1 + 5 * value
            let z = pow(x / (5 + 5 * value), 2) + pow(y / height, 2)
            let depth = sqrt(max(0, 1 - z))
            let light = cos(2 * atan2(x / 7, depth) + 0.6 * y - 2 * a)
            return z > 1.1 ? 0 : (0.42 + 0.54 * depth) * (1 - value * 0.54 * (1 - light))
        case .interrupted:
            let radius = hypot(x, y)
            return abs(x + y) < 1.6 ? 0 : 1.25 - abs(radius - 4.5)
        case .success:
            let delta = x < -1 ? y - x - 4 : y + x - 2
            return x >= -5 && x <= 5 ? 1.4 - abs(delta) : 0
        case .settled, .thinking: return 0
        }
    }
}
