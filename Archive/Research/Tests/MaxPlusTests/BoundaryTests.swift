import Foundation
import Testing

@testable import MaxPlus

@Test func protectedOrderPairsTheSamePromptAcrossBothPasses() {
    let second = Array(3..<106) + [0, 1, 2]
    #expect(Stage.final.replyCount == 212)
    for i in 0..<106 {
        #expect(ProbeOrder.index(i, pass: 1, count: 106) == second[i])
        #expect(ProbeOrder.secondPassOffset(for: i, count: 106) == 106 + second.firstIndex(of: i)!)
    }
}

@Test func replyEstimateIncludesControlsOnlyForProtectedRuns() {
    var o = StudioOptions.current
    o.budget = 16
    o.finalists = 2
    // 16 pilots, 6 cuts, 2 checks, 4 comparison blocks, 3 controls and 2 finalists.
    #expect(o.replyLimit == 1268)
    o.comparison = .off
    #expect(o.replyLimit == 1236)
    o.protectedRun = false
    #expect(o.replyLimit == 176)
    o.method = .grid
    #expect(o.replyLimit == 200)
    o.backends = []
    #expect(o.replyLimit == 0)
}

@Test func benchmarkRequestKeepsThePublishedMethodOrder() {
    let r = BenchmarkRequest(suite: .history, blocks: 2, budget: 16, finalists: 1)
    #expect(r.count == 16)
    #expect(
        r.arguments == [
            "blind", "9300", "2", "16", "0",
            "3.4,3.3,3.2,3.1,3.0,coordinate,random", "warm", "1",
        ])
}

// Research document decoding was formerly coupled to the ordinary bounded-read check.
@Test func researchPlanDocumentsRetainTheirBoundedCanonicalImport() throws {
    let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    var data = try JSONEncoder().encode(Experiment())
    data.append(Data(repeating: 32, count: 16384 - data.count))
    try data.write(to: url)
    let valid = try StudioFiles.readDocument(url, limit: Experiment.capacity)
    #expect(try Experiment.importPlan(valid) == Experiment())
    try (data + Data([32])).write(to: url)
    #expect(throws: AppFailure.self) { try StudioFiles.readDocument(url, limit: Experiment.capacity) }
}
