import AppKit
import Observation

enum LocalInstallation {
    static let home: URL = {
        #if DEBUG
            if CommandLine.arguments.contains("--check-installation"),
                let folder = ProcessInfo.processInfo.environment["TENSOR_TEST_HOME"]
            {
                return URL(filePath: folder).resolvingSymlinksInPath()
            }
        #endif
        return URL.applicationSupportDirectory.appending(path: "0xTensor")
    }()
    static let full = home.appending(path: "Local-v1/outputs/Heretic Max Plus")
    static let core = home.appending(path: "Core-v1/outputs/Heretic Max Plus")
    static var hasFull: Bool { FileManager.default.fileExists(atPath: full.path) }
    static var hasCore: Bool { FileManager.default.fileExists(atPath: core.path) }
    static var root: URL { hasFull || !hasCore ? full : core }
    static var installed: Bool {
        hasFull || (hasCore && SelectionStore().hasSavedChoice)
    }
    static func managed(_ url: URL) -> Bool {
        [full, core].contains { $0.standardizedFileURL.path == url.standardizedFileURL.path }
    }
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
    #if DEBUG
    func previewFirstRun() {
        installed = false
        available = 90 << 30
    }
    #endif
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
        #if DEBUG
        if CommandLine.arguments.contains("--preview") && available != nil { return }
        #endif
        available = try? URL.homeDirectory.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey]
        ).volumeAvailableCapacityForImportantUsage
        #if DEBUG
            if CommandLine.arguments.contains("--experience-preview") || CommandLine.arguments.contains("--preview") { return }
        #endif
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
        panel.message =
            "Choose a trusted Heretic Max Plus folder for this session. 0xTensor will verify it before starting the engine."
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        begin(store, external: folder)
    }

    func begin(_ store: Workspace, external: URL? = nil) {
        guard !running, !store.catalog.busy, store.engine.standalone else { return }
        let installing = external == nil && !LocalInstallation.installed
        guard !installing || !insufficientMemory else { return }
        running = true
        error = nil
        paused = false
        let activityID = UUID()
        if installing { store.presence.begin(id: activityID, category: .setup) }
        operation = Task {
            defer {
                if installing {
                    store.presence.finish(
                        id: activityID,
                        outcome: paused ? .cancelled : error == nil ? .succeeded : .failed)
                }
                operation = nil
                event = nil
                running = false
                installed = LocalInstallation.installed
            }
            do {
                let firstChoice = "setup.unverifiedStarter"
                if installing {
                    if !store.selections.hasSavedChoice {
                        store.selections.defaults.set(choice.rawValue, forKey: firstChoice)
                    }
                    try await install()
                }
                try Task.checkCancellation()
                event = SetupEvent(message: "Verifying your local engine…")
                if external == nil, !store.selections.hasSavedChoice,
                   let raw = store.selections.defaults.string(forKey: firstChoice),
                   let starter = Weights(rawValue: raw) {
                    // Do not promote the starter merely because its download completed.
                    running = false
                    guard store.catalog.testAndUse(.installed(starter), in: store) else {
                        throw AppFailure("Unlock 0xTensor and retry setup.")
                    }
                } else {
                    let root = external ?? LocalInstallation.root
                    let record = try? store.selections.load()
                    // Verify the service even if the saved selection is unreadable.
                    // Workspace owns recovery. A missing old model must not strand setup.
                    let chosen = record?.pending == nil ? record?.current.profile : nil
                    if let chosen, external != nil || !store.selections.hasSavedChoice {
                        try await store.engine.connectInstallation(root, selected: chosen)
                    } else {
                        try await store.engine.connectInstallation(root, selected: nil)
                    }
                }
            } catch {
                if Task.isCancelled { paused = true } else { self.error = error.localizedDescription }
            }
        }
    }

    /// Add the starter pair alongside a working small-model installation. Adopt it on next launch.
    func addStarterPair(_ store: Workspace) {
        guard !running, !store.updates.busy, !LocalInstallation.hasFull, !insufficientMemory,
            store.engine.root.standardizedFileURL.path == LocalInstallation.core.path
        else { return }
        running = true
        paused = false
        error = nil
        let id = UUID()
        store.presence.begin(id: id, category: .setup)
        operation = Task {
            defer {
                store.presence.finish(
                    id: id, outcome: paused ? .cancelled : error == nil ? .succeeded : .failed)
                running = false
                operation = nil
                event = nil
                installed = LocalInstallation.installed
            }
            do {
                try await install()
                store.toast("Reopen 0xTensor to use the starter models")
            } catch {
                if Task.isCancelled { paused = true } else { self.error = error.localizedDescription }
            }
        }
    }

    /// Bootstrap a model-independent runtime. A catalog transfer owns and cancels this operation.
    func prepareCore() async throws -> URL {
        if LocalInstallation.hasCore || LocalInstallation.hasFull { return LocalInstallation.root }
        guard !running else { throw AppFailure("Setup is already running.") }
        running = true
        defer {
            running = false
            event = nil
        }
        try await install("core")
        return LocalInstallation.root
    }

    func maintain(_ store: Workspace, rollback: Bool) {
        let root = store.engine.standalone ? LocalInstallation.root : store.engine.root
        guard store.canChangeEngine, !store.hasPendingSave, LocalInstallation.managed(root)
        else { return }
        running = true
        error = nil
        paused = false
        let id = UUID()
        store.presence.begin(id: id, category: .setup)
        operation = Task {
            defer {
                running = false
                event = nil
                operation = nil
                store.presence.finish(id: id, outcome: error == nil ? .succeeded : .failed)
            }
            let previous = store.engine.online ? store.engine.profile : nil
            var drained = false
            do {
                if !store.engine.standalone {
                    try await store.engine.drain()
                    drained = true
                }
                guard try !Listener.hasListener() else { throw Listener.conflict }
                let suffix = root.standardizedFileURL.path == LocalInstallation.core.path ? "-core" : ""
                try await install((rollback ? "rollback" : "repair") + suffix)
                try await Task.detached { try RuntimeIntegrity.verify(root, stock: true) }.value
                drained = false
                if let previous { try await store.engine.activate(previous) }
                store.toast("Runtime verified")
            } catch {
                var reason = error.localizedDescription
                // A cancelled or failed install can leave the prior, atomic tree in place.
                // Only reconnect that tree after the same checks as a fresh launch.
                if drained, let previous {
                    do {
                        try await Task {
                            try await Task.detached { try RuntimeIntegrity.verify(root, stock: true) }.value
                            try await store.engine.activate(previous)
                        }.value
                    } catch {
                        reason += " Couldn’t restore the previous model. " + error.localizedDescription
                    }
                }
                self.error = reason
                store.banner = self.error
            }
        }
    }

    private func install(_ mode: String = "") async throws {
        guard let folder = Bundle.main.resourceURL?.appending(path: "Distribution") else {
            throw AppFailure("Open 0xTensor from Applications to install the local engine.")
        }
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(filePath: "/bin/zsh")
        task.arguments = [
            "-f", folder.appending(path: "Bootstrap.zsh").path, LocalInstallation.home.path,
        ]
        if !mode.isEmpty { task.arguments?.append(mode) }
        task.environment = [
            "HOME": NSHomeDirectory(), "LANG": "en_US.UTF-8", "PATH": "/usr/bin:/bin",
            "TMPDIR": NSTemporaryDirectory(),
        ]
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
        let present = mode.contains("core") ? LocalInstallation.hasCore : LocalInstallation.hasFull
        guard task.terminationStatus == 0, event?.ready == true, present else {
            throw AppFailure(
                event?.failed == true
                    ? (event?.message ?? "Setup failed.")
                    : "Setup couldn’t finish. Check available space and your connection, then try again."
            )
        }
    }
}
