import Foundation

/// Ephemeral projection of accepted samples. It never feeds back into the scheduler,
/// changes the experiment archive, or retains answers or question text.
struct MeasurementActivity {
    private(set) var count = 0
    private(set) var answers = [Bool]()
    private(set) var candidates = [String]()
    private(set) var retained: Set<String>?
    private(set) var active: String?
    private(set) var best: String?

    mutating func start(_ id: String, questions: Int) {
        count = questions
        active = id
        answers.removeAll(keepingCapacity: true)
    }

    mutating func accept(_ correct: Bool) {
        guard answers.count < count else { return }
        answers.append(correct)
    }

    mutating func screen(_ ids: [String], keeping: [String]? = nil) {
        candidates = ids
        retained = keeping.map(Set.init)
    }

    /// Use only completed stages. A candidate still waiting its turn isn't eliminated.
    mutating func observe(_ run: Campaign, next: Stage?) {
        if let intent = run.plan.intent {
            let finalists = run.at(.final).map(\.result.id)
            screen(intent.trials.map(\.id), keeping: finalists.isEmpty ? nil : finalists)
            return
        }
        let pilots = run.at(.pilot).map(\.result.id)
        let advanced: [String]?
        switch next {
        case .check, .crossover: advanced = run.at(.cut).map(\.result.id)
        case .origin, .final: advanced = run.at(.check).map(\.result.id)
        case .closing: advanced = run.at(.final).map(\.result.id)
        default: advanced = nil
        }
        screen(pilots, keeping: advanced)
    }

    mutating func record(_ id: String, score: Double?, prior: [Double]) {
        guard let score, let previous = prior.max(), score.isFinite, score > previous else { return }
        best = id
    }
}
