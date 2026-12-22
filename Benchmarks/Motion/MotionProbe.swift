import AppKit
import CryptoKit
import QuartzCore
import SwiftUI

// A display-link gap measures main-thread scheduling pressure, not GPU presentation.
@MainActor private final class Frames: NSObject {
    var previous = 0.0
    var gaps: [Double] = []
    var late = 0
    @objc func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        if previous != 0 {
            let delta = now - previous
            gaps.append(delta * 1000)
            if delta > max(link.targetTimestamp - link.timestamp, 1.0 / 60) * 1.5 { late += 1 }
        }
        previous = now
    }
}

@main @MainActor enum MotionProbe {
    static func main() async {
        do { try await run() } catch {
            FileHandle.standardError.write(Data("Probe stopped: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func run() async throws {
        let root = ProcessInfo.processInfo.environment["TENSOR_MOTION_INSTALLATION"]
            .map { URL(filePath: $0).resolvingSymlinksInPath() } ?? LocalInstallation.root
        try Listener.verify(at: root)
        try await Listener.confirm()
        let initial = try await EngineStats.read()
        guard initial.active_requests?.isEmpty == true else { throw AppFailure("Engine busy") }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let vault = Vault(
            folder: .temporaryDirectory.appending(path: UUID().uuidString),
            key: SymmetricKey(size: .bits256))
        let store = Workspace(vault: vault)
        store.ready = true
        store.locked = false
        store.engine.attachProbe(root, initial)
        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 660),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.title = "0xTensor · Motion benchmark"
        window.ignoresMouseEvents = true
        window.center()
        let host = NSHostingView(
            rootView: Home().environment(store).applicationTheme()
                .environment(\.scenePhase, .active).allowsHitTesting(false))
        window.contentView = host
        // Background by default. Present only for explicitly requested on-display checks.
        let visible = ProcessInfo.processInfo.environment["TENSOR_VISIBLE_BENCHMARK"] == "1"
        if visible { window.orderFrontRegardless() }
        else { host.layoutSubtreeIfNeeded() }
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(500))
        let tasks = [
            "Return only this exact sequence, with one space between numbers and no other text:\n"
                + (1...64).map(String.init).joined(separator: " "),
            "Copy the following Markdown table exactly and output nothing else:\n|ID|Count|\n|---|---|\n"
                + (1...18).map { "|item\($0)|\($0*3)|" }.joined(separator: "\n"),
            "Copy these Swift statements exactly, including the single fenced code block. No explanation.\n~~~swift\n"
                + (1...16).map { "let sample\($0) = \($0*7)" }.joined(separator: "\n") + "\n~~~",
        ]
        for arg in CommandLine.arguments.dropFirst() {
            guard let i = Int(arg), tasks.indices.contains(i) else {
                throw AppFailure("Unknown workload")
            }
            let stats = try await EngineStats.read()
            guard stats.active_requests?.isEmpty == true, stats.memory_pressure != "critical",
                !["critical", "serious"].contains(stats.thermal_state)
            else { throw AppFailure("Busy or constrained") }
            if store.temporary { store.toggleTemporary() }
            store.toggleTemporary()
            guard store.temporary else { throw AppFailure("Must use temporary chat") }
            store.effort = .none
            store.draft.text = tasks[i]
            try await Task.sleep(for: .milliseconds(180))
            let observer = Frames()
            guard let screen = NSScreen.main else { throw AppFailure("A display is required") }
            let display = screen.displayLink(target: observer, selector: #selector(Frames.tick))
            display.add(to: .main, forMode: .common)
            defer { display.invalidate() }
            let start = CACurrentMediaTime()
            let cpu = clock()
            store.send()
            guard store.busy else { throw AppFailure("Did not start") }
            var first: Double?
            while store.busy {
                if !visible { host.layoutSubtreeIfNeeded() }
                if first == nil, store.current?.turns.last?.answer.isEmpty == false {
                    first = CACurrentMediaTime() - start
                }
                if CACurrentMediaTime() - start > 100 {
                    store.stop()
                    throw AppFailure("Timed out")
                }
                try await Task.sleep(for: .milliseconds(8))
            }
            let wall = CACurrentMediaTime() - start
            let appCPU = Double(clock() - cpu) / Double(CLOCKS_PER_SEC)
            display.invalidate()
            guard let turn = store.current?.turns.last, turn.state == .complete,
                let seconds = turn.seconds, let tokens = turn.tokens, let ttft = turn.firstText
            else {
                throw AppFailure(store.current?.turns.last?.issue ?? "Missing measurements")
            }
            let after = try await EngineStats.read()
            let gaps = observer.gaps.sorted()
            let record: [String: Any] = [
                "visible": visible, "task": i, "tokens": tokens, "wall": wall, "stream": seconds, "first": ttft,
                "observed": first ?? wall, "speed": turn.speed ?? 0, "effective": Double(tokens) / wall,
                "cpu": appCPU, "p95ms": gaps.isEmpty ? 0 : gaps[Int(Double(gaps.count) * 0.95)],
                "late": observer.late, "ticks": gaps.count, "thermal": after.thermal_state,
                "pressure": after.memory_pressure, "sha": StudioFiles.digest(Data(turn.answer.utf8)),
                "released": stats.weights.released,
            ]
            let data = try JSONSerialization.data(withJSONObject: record, options: .sortedKeys)
            FileHandle.standardOutput.write(data + Data([10]))
            try await Task.sleep(for: .milliseconds(360))
        }
    }
}
