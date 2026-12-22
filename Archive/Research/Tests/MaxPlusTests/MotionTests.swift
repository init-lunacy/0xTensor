import AVFoundation
import Foundation
import Testing

@testable import MaxPlus

@Test func measurementsShowOnlyAcceptedChecksAndProvenImprovements() {
    var data = MeasurementActivity()
    data.start("a", questions: 2)
    data.accept(true)
    data.accept(false)
    data.accept(true)
    #expect(data.answers == [true, false])
    data.screen(["a", "b", "c"])
    #expect(data.retained == nil)
    data.screen(["a", "b", "c"], keeping: ["b"])
    #expect(data.retained == ["b"])
    data.start("b", questions: 14)
    #expect(data.answers.isEmpty)
    data.record("b", score: 60, prior: [])
    data.record("b", score: 60, prior: [60])
    #expect(data.best == nil)
    data.record("b", score: 61, prior: [60])
    #expect(data.best == "b")
}
