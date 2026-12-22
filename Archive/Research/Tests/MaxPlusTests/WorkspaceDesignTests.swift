import Foundation
import Testing

@testable import MaxPlus

@Test func visualSelectionCannotPromoteAFasterMiss() throws {
    let plan = Experiment()
    var run = try Measurement(plan: plan, probes: [])
    for (index, trial) in plan.trials.enumerated() {
        let samples = (0..<4).map { item in
            TrialSample(prompt: "p\(item)", pass: 0, correct: index == 0 || item != 1,
                        seconds: index == 0 ? 1.2 : 1, firstText: 0.2, peakGiB: 16,
                        decodeRate: index == 0 ? nil : 95, thermal: "nominal")
        }
        run.results.append(TrialResult(trial: trial, samples: samples))
    }
    #expect(run.winner == nil)
    run.finished = true
    let lines = ComparisonLine.measurements(run)
    #expect(lines[0].display(.decode) == "—")
    #expect(lines[1].assessment.contains("accuracy"))
    #expect(lines[1].contrast(with: lines[0])?.contains("fewer") == true)
    #expect(run.winner?.id == lines[0].result.id)
}
