import AppKit
import Observation

enum LocalInstallation {
    static let home: URL = {
        #if DEBUG
            if CommandLine.arguments.contains("--check-installation"),
                let folder = ProcessInfo.processInfo.environment["TENSOR_TEST_HOME"] {
                return URL(filePath: folder).resolvingSymlinksInPath()
            }
        #endif
        return URL.applicationSupportDirectory.appending(path: "0xTensor")
    }()
    static let root = home.appending(path: "Local-v1/outputs/Heretic Max Plus")
    static var installed: Bool { FileManager.default.fileExists(atPath: root.path) }
    static let minimumMemory: UInt64 = 32 << 30
    static let requiredSpace: Int64 = 48_000_000_000
}

struct SetupEvent: Decodable {
    let message: String
    var file: String?
    var completed, total: Int64?
    var ready, failed: Bool?

    var fraction: Double? {
        guard let completed, let total, total > 0 else { return nil }
        return min(1, max(0, Double(completed) / Double(total)))
    }
}

/// One owner for onboarding, including a warm launch and cancellation during download.
@MainActor @Observable final class LocalSetup {
    var offline = false
    var choice = Weights.focus
    private(set) var event: SetupEvent?
    private(set) var error: String?
    private(set) var paused = false
    private(set) var running = false
    private(set) var installed = LocalInstallation.installed
    private(set) var available: Int64?
    @ObservationIgnored private var worker: Process?
    @ObservationIgnored private var operation: Task<Void, Never>?
    private var checked = false

    var insufficientMemory: Bool {
        ProcessInfo.processInfo.physicalMemory < LocalInstallation.minimumMemory
    }
    var insufficientDisk: Bool {
        guard let available else { return false }
        return available < LocalInstallation.requiredSpace && !canResume
    }
    var canResume: Bool {
        let cache = LocalInstallation.home.appending(path: "Downloads")
        return (try? FileManager.default.contentsOfDirectory(atPath: cache.path).isEmpty) == false
    }

    func appear(_ store: Workspace) {
        available = try? URL.homeDirectory.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey]
        ).volumeAvailableCapacityForImportantUsage
        guard !checked else { return }
        checked = true
        if installed { begin(store) }
    }

    func cancel() {
        operation?.cancel()
        if let worker, worker.isRunning { worker.terminate() }
    }

    func chooseExisting(_ store: Workspace) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Verify and start"
        panel.message = "Choose a trusted Heretic Max Plus folder for this session. 0xTensor will verify it before starting the engine."
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        begin(store, external: folder)
    }

    func begin(_ store: Workspace, external: URL? = nil) {
        guard !running, store.engine.standalone else { return }
        let installing = external == nil && !LocalInstallation.installed
        guard !installing || !insufficientMemory else { return }
        running = true
        error = nil
        paused = false
        operation = Task {
            defer {
                operation = nil
                event = nil
                running = false
                installed = LocalInstallation.installed
            }
            do {
                if installing {
                    try await install()
                    Profile(weights: choice).remember()
                }
                try Task.checkCancellation()
                event = SetupEvent(message: "Verifying your local engine…")
                try await store.engine.connectInstallation(external ?? LocalInstallation.root)
                if Profile.preferred.deployment == nil {
                    store.lab.studio.select(.installed(Profile.preferred.weights))
                }
            } catch {
                if Task.isCancelled { paused = true }
                else { self.error = error.localizedDescription }
            }
        }
    }

    private func install() async throws {
        guard let folder = Bundle.main.resourceURL?.appending(path: "Distribution") else {
            throw AppFailure("Open 0xTensor from Applications to install the local engine.")
        }
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(filePath: "/bin/zsh")
        task.arguments = ["-f", folder.appending(path: "Bootstrap.zsh").path, LocalInstallation.home.path]
        task.environment = ["HOME": NSHomeDirectory(), "LANG": "en_US.UTF-8", "PATH": "/usr/bin:/bin",
                            "TMPDIR": NSTemporaryDirectory()]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        task.standardInput = FileHandle.nullDevice
        try task.run()
        worker = task
        defer {
            if task.isRunning { task.terminate() }
            worker = nil
        }
        for try await line in pipe.fileHandleForReading.bytes.lines {
            try Task.checkCancellation()
            let value = try JSONDecoder().decode(SetupEvent.self, from: Data(line.utf8))
            event = value
        }
        while task.isRunning { try await Task.sleep(for: .milliseconds(50)) }
        try Task.checkCancellation()
        guard task.terminationStatus == 0, event?.ready == true, LocalInstallation.installed else {
            throw AppFailure(event?.failed == true ? (event?.message ?? "Setup failed.") :
                "Setup couldn’t finish. Check available space and your connection, then try again.")
        }
    }
}
