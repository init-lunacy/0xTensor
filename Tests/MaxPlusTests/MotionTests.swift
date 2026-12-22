import AVFoundation
import Foundation
import Testing

@testable import MaxPlus

@Test func matricesHaveBoundedInkAndFiniteHandoffs() {
    for mark in MatrixMotif.allCases {
        let first = MatrixPattern(mark, phase: 0, value: 0.8)
        #expect(first == MatrixPattern(mark, phase: 1, value: 0.8))
        #expect(first.levels.count == 325)
        #expect(first.levels.contains { $0 > 0 })
        let middle = MatrixPattern(mark, phase: 0.31, value: 0.8)
        #expect((middle != first) == mark.cycles)
        for i in 0..<32 {
            let frame = MatrixPattern(mark, phase: Double(i) / 32, value: i == 0 ? .nan : 2)
            #expect(frame.levels.allSatisfy { $0 <= 7 })
        }
        let source = MatrixPattern(.search, phase: 0.75)
        var arriving = first
        arriving.transition(from: source, fraction: 0)
        #expect(arriving == source)
        arriving = first
        arriving.transition(from: source, fraction: 1)
        #expect(arriving == first)
    }
}

@Test func downloadDotsAreMeasuredAndMonotone() {
    var prior = 0
    for i in 0...100 {
        let mark = MatrixPattern(.download, phase: 0, value: Double(i) / 100)
        let sum = mark.levels.reduce(0) { $0 + Int($1) }
        #expect(sum >= prior)
        prior = sum
    }
    #expect(prior == 133 * 7)
}

@Test func liveEventsAreIndependentOfLabelsAndStopOnTerminalEdges() throws {
    var turn = Turn(question: "test", mode: .web, effort: .auto)
    func event(_ json: String) throws {
        let event = try JSONDecoder().decode(StreamEvent.self, from: Data(json.utf8))
        try event.merge(into: &turn, elapsed: 1)
    }
    try event(#"{"activity":"Searching Exa · test"}"#)
    #expect(ResponseActivity(turn: turn).motif == .search)
    try event(#"{"work":"reading","activity":"Example"}"#)
    #expect(ResponseActivity(turn: turn).motif == .reading)
    try event(#"{"work":"tool"}"#)
    #expect(ResponseActivity(turn: turn).motif == .tool)
    #expect(turn.actions.count == 2)
    try event(#"{"work":"unknown"}"#)
    #expect(ResponseActivity(turn: turn).motif == .thinking)
    try event(#"{"work":"code"}"#)
    try event(#"{"choices":[{"delta":{"reasoning_content":"test"}}]}"#)
    #expect(ResponseActivity(turn: turn).motif == .thinking)
    try event(#"{"choices":[{"delta":{"content":"ok"}}]}"#)
    #expect(!ResponseActivity(turn: turn).motif.cycles)
    for state in [Turn.State.stopped, .failed, .complete] {
        turn.answer = ""
        turn.work = .tool
        turn.state = state
        #expect(!ResponseActivity(turn: turn).motif.cycles)
    }
}

@Test func writingIndicatorStopsAtTheOrdinaryFence() {
    let body = "~~~swift\nprint(1)\n"
    #expect(WidgetStream(body, streaming: true).writingCode)
    #expect(!WidgetStream(body + "~~~\n", streaming: true).writingCode)
    #expect(!WidgetStream(body, streaming: false).writingCode)
    #expect(!WidgetStream("~~~max-ui\n{", streaming: true).writingCode)
}

@Test func voiceTracksInputWithoutOpeningAnAudioDevice() throws {
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1))
    let pcm = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 128))
    pcm.frameLength = 128
    let samples = try #require(pcm.floatChannelData?[0])
    let meter = VoiceLevel()
    for amplitude: Float in [0, 0.1, 1] {
        samples.update(repeating: amplitude, count: 128)
        meter.measure(pcm)
        if amplitude == 0 { #expect(meter.value == 0) }
        if amplitude == 0.1 { #expect((0.6...0.8).contains(meter.value)) }
        if amplitude == 1 { #expect(meter.value == 1) }
    }
    #expect(VoiceLevel.scaled(decibels: .nan) == 0)
}

@Test func publicMotionIsPrivateAndHasNoIdleClock() {
    let id = UUID()
    let done = PresenceActivity(id: id, category: .chat, outcome: .succeeded)
    #expect(
        PresenceSignal(state: .idle, activity: done, engine: .ready, locked: false).motif == .success)
    #expect(PresenceSignal(state: .idle, activity: nil, engine: .ready, locked: false).motif == nil)
    #expect(
        PresenceSignal(state: .speaking, activity: done, engine: .loading, locked: true).motif == nil)
    let motion = InterfaceMotion(choice: .brisk, systemReduced: true)
    #expect(motion.morphDuration == 0 && motion.bloom == nil && motion.arrival(4) == nil)
}
