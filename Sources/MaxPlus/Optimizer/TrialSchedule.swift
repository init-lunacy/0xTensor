import Foundation

/// The order is part of the evidence format. The second pass starts at item 3.
/// Validation pairs observations by applying the inverse rotation.
enum ProbeOrder {
    static let stride = 3
    static func index(_ position: Int, pass: Int, count: Int) -> Int {
        (position + pass * stride) % count
    }
    static func secondPassOffset(for index: Int, count: Int) -> Int {
        count + (index + count - stride) % count
    }
}

enum Stage: String, Codable, Sendable {
    case opening = "Opening Max Plus"
    case pilot = "Search"
    case cut = "Elimination"
    case crossover = "Controlled comparison"
    case check = "Validation"
    case origin = "Starting model"
    case final = "Final"
    case closing = "Closing Max Plus"
    var full: Bool { self == .opening || self == .closing || self == .origin || self == .final }
    var passes: Int { full ? 2 : 1 }
    var replyCount: Int { range.count * passes }
    var range: Range<Int> {
        switch self {
        case .pilot: 0..<8
        case .cut: 8..<14
        case .check: 14..<20
        case .crossover: 20..<28
        default: 0..<Corpus.combined.count
        }
    }
}
extension StudioOptions {
    var usesRacing: Bool { planner != nil && method == .portfolio }

    func cohortSize(_ count: Int) -> Int {
        let survivors = usesRacing && count >= 6 ? (count + 2) / 3 : (count + 1) / 2
        return max(finalists, survivors)
    }

    /// Confirmation and progress use the same upper bound. The scheduler can stop early.
    var replyLimit: Int {
        guard let domain = try? Domain(self) else { return 0 }
        let pilots = min(domain.count, budget)
        let cut = min(usesRacing ? pilots - 1 : pilots, cohortSize(pilots))
        let check = min(cut, cohortSize(cut))
        let screening =
            pilots * Stage.pilot.replyCount + cut * Stage.cut.replyCount
            + check * Stage.check.replyCount
        let comparison = comparisons == .off ? 0 : 4 * Stage.crossover.replyCount
        let controls = Stage.opening.replyCount + Stage.origin.replyCount + Stage.closing.replyCount
        let finals = min(finalists, pilots - 1) * Stage.final.replyCount
        return screening + comparison + (protectedRun ? controls + finals : 0)
    }
}
