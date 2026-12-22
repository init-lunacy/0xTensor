import AVFoundation
import Observation
import UIKit

@MainActor @Observable final class Session {
    static let prompts = [
        "Could you take a look at this and tell me what you would change first?",
        "Compare Max Plus with Swift Imprint and show me a chart of the results.",
        "Move my meeting from Thursday to Friday and leave the afternoon open.",
        "Actually, wait, keep the original draft and send the shorter version instead.",
        "The first run took 15 seconds and the second one used 64 megabytes.",
        ""
    ]
    private(set) var revision = 0
    var takes: [Take] {
        didSet { revision += 1 }
    }
    private let lines: [String]
    init(lines: [String] = Session.prompts) {
        self.lines = lines
        takes = lines.enumerated().map { Take(id: $0.offset, reference: $0.element) }
    }
    var index = 0
    var recording = false
    var preparing = false
    var progress: String?
    var problem: String?
    var scores = [Score]()
    private var engine: AVAudioEngine?
    private var pcm: PCM?
    private var work: Task<Void, Never>?
    private var token = UUID()
    var busy: Bool { recording || preparing || progress != nil }
    var ready: [Take] { takes.filter(\.ready) }
    var summary: String {
        let seconds = ready.reduce(0) { $0 + $1.duration }
        return "Voice Lab · \(UIDevice.current.systemName) \(UIDevice.current.systemVersion) · en-US\n" +
            "\(ready.count) clips · \(String(format: "%.1f", seconds)) s · 2 passes\n" +
            scores.map { $0.id + "\n" + $0.summary(ready) }.joined(separator: "\n") +
            "\nWarm batch latency · app footprint only"
    }

    func start() {
        guard !busy else { return }
        preparing = true
        problem = nil
        let owner = token
        work = Task {
            let allowed = await AVAudioApplication.requestRecordPermission()
            guard token == owner else { return }
            preparing = false
            do {
                guard allowed else { throw LabError.permission }
                let audio = AVAudioSession.sharedInstance()
                try audio.setCategory(.record, mode: .measurement)
                try audio.setActive(true)
                let source = AVAudioEngine()
                let node = source.inputNode
                let format = node.outputFormat(forBus: 0)
                let buffer = try PCM(format)
                node.installTap(onBus: 0, bufferSize: 2048, format: format) { @Sendable chunk, _ in
                    buffer.append(chunk)
                }
                engine = source
                pcm = buffer
                try source.start()
                recording = true
                do { try await Task.sleep(for: .seconds(PCM.limit)) } catch { return }
                if owner == token { stop() }
            } catch {
                closeInput()
                problem = error.localizedDescription
            }
        }
    }

    private func closeInput() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        pcm = nil
        recording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    func stop() {
        guard let pcm else { return }
        work?.cancel()
        closeInput()
        do {
            takes[index].samples = try pcm.finish()
            scores = []
        } catch { problem = error.localizedDescription }
    }
    func cancel() {
        token = UUID()
        work?.cancel()
        work = nil
        if engine != nil { closeInput() }
        preparing = false
        progress = nil
    }
    func clear() {
        cancel()
        scores = []
        problem = nil
        index = 0
        takes = lines.enumerated().map { Take(id: $0.offset, reference: $0.element) }
    }
    func run() {
        guard !busy, !ready.isEmpty else { return }
        guard let model = Bundle.main.url(forResource: "ggml-base", withExtension: "bin")
        else { problem = LabError.load.localizedDescription; return }
        let clips = ready
        scores = []
        problem = nil
        progress = "Preparing…"
        let owner = token
        work = Task {
            defer { if token == owner { progress = nil } }
            do {
                let results = try await Comparison.run(clips, model: model) { [weak self] message in
                    await self?.update(message, owner: owner)
                }
                guard token == owner else { return }
                scores = results
            } catch {
                guard token == owner else { return }
                problem = "Comparison stopped during \(progress ?? "setup"). \(error.localizedDescription)"
            }
        }
    }
    private func update(_ value: String, owner: UUID) {
        if token == owner { progress = value }
    }
}
