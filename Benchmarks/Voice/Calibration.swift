import Foundation

/// Only scalar timing summaries leave this function. Estimate gaps inside the
/// utterance, ignoring silence before and after speech and isolated impacts.
struct Cadence: Sendable, Equatable {
    let clips, gaps, wordsPerMinute, patience: Int

    /// Match the 20 ms frame size of the interruption classifier. Short
    /// isolated sounds and leading/trailing air are excluded.
    static func frames(_ samples: [Float]) -> [Int] {
        guard samples.count >= 3200 else { return [] }
        let energy = stride(from: 0, through: samples.count - 320, by: 320).map { i in
            sqrt(samples[i..<i+320].reduce(Float.zero) { $0 + $1*$1 } / 320)
        }
        let sorted = energy.sorted()
        let peak = sorted[sorted.count * 95 / 100]
        let gate = max(0.002, peak * 0.075, sorted[sorted.count / 10] * 2.5)
        guard peak > gate else { return [] }
        return (1..<energy.count-1).filter {
            energy[$0-1] >= gate && energy[$0] >= gate && energy[$0+1] >= gate
        }
    }

    static func measure(_ references: [([Float], Int)]) -> Self? {
        var pauses = [Int](), rates = [Double]()
        for (samples, count) in references where count >= 4 && samples.count >= 16000 {
            let active = frames(samples)
            guard let begin = active.first, let end = active.last, end - begin > 45 else { continue }
            let rate = Double(count) * 3000 / Double(end - begin)
            guard (40...320).contains(rate) else { continue }
            rates.append(rate)
            for (a, b) in zip(active, active.dropFirst()) {
                let gap = (b - a - 3) * 20
                if (120...1800).contains(gap) { pauses.append(gap) }
            }
        }
        guard rates.count >= 3, pauses.count >= 3 else { return nil }
        let gap = pauses.sorted()[(pauses.count - 1) * 3 / 4]
        return Cadence(clips: rates.count, gaps: pauses.count,
                       wordsPerMinute: Int(rates.sorted()[rates.count / 2].rounded()),
                       patience: min(640, max(160, ((gap + 159) / 160) * 160)))
    }
}

struct OverlapProfile {
    let response: Int
    let acknowledgment: Int
    var minimum: Int? {
        guard acknowledgment + 40 < response, acknowledgment < 320 else { return nil }
        return min(320, (acknowledgment / 40 + 1) * 40)
    }

    init?(_ clips: [[Float]]) {
        guard clips.count == 6 else { return nil }
        let spans = clips.compactMap { clip -> Int? in
            let frames = Cadence.frames(clip)
            guard let a = frames.first, let b = frames.last, b >= a + 2 else { return nil }
            return (b - a + 3) * 20
        }
        guard spans.count == 6 else { return nil }
        acknowledgment = spans[0...2].sorted()[1]
        response = spans[3...5].sorted()[1]
    }
}
