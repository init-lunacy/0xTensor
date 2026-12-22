import AppKit

@MainActor final class ModelImport {
    struct Selection {
        let source: URL
        let draft: URL?
        var nativeMLX = false
        var allowProviderDownload = false
    }
    private var importer: Process?
    private var running = false
    func cancel() { if let importer, importer.isRunning { importer.terminate() } }

    static func choose() -> Selection? {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = true
        picker.message =
            "Choose an MLX folder or one complete GGUF file. The Library creates an isolated local copy."
        guard picker.runModal() == .OK, let source = picker.url else { return nil }
        var needsDraft = true
        var nativeMLX = false
        if source.pathExtension == "gguf" {
            let choice = NSAlert()
            choice.messageText = "Choose how to run this GGUF"
            choice.informativeText =
                "Use llama.cpp alone for an 8K text model, or add a matching local DFlash2 draft to test compatible Splash engines as well."
            choice.addButton(withTitle: "llama.cpp only")
            choice.addButton(withTitle: "Add draft…")
            choice.addButton(withTitle: "Cancel")
            choice.buttons[0].isEnabled = StudioHardware.llamaAvailable
            switch choice.runModal() {
            case .alertFirstButtonReturn: needsDraft = false
            case .alertSecondButtonReturn: break
            default: return nil
            }
        }
        if source.pathExtension != "gguf" {
            let choice = NSAlert()
            choice.messageText = "Choose how to run this MLX model"
            choice.informativeText = "MLX-LM supports compatible text models without a draft. This choice allows downloading the verified optional MLX-LM provider if needed. Splash requires a matching local DFlash2 draft."
            choice.addButton(withTitle: "Use MLX-LM")
            choice.buttons[0].isEnabled = StudioHardware.mlxAvailable
            choice.addButton(withTitle: "Add Splash draft…")
            choice.addButton(withTitle: "Cancel")
            switch choice.runModal() {
            case .alertFirstButtonReturn: nativeMLX = true; needsDraft = false
            case .alertSecondButtonReturn: break
            default: return nil
            }
        }
        var selected: URL?
        if needsDraft {
            let draft = NSOpenPanel()
            draft.canChooseDirectories = true
            draft.canChooseFiles = false
            draft.message = "Select the matching DFlash2 folder for Splash."
            guard draft.runModal() == .OK, let url = draft.url else { return nil }
            selected = url
        }
        return Selection(source: source, draft: selected, nativeMLX: nativeMLX, allowProviderDownload: nativeMLX)
    }

    func run(_ selection: Selection, root: URL) async throws -> (id: String, created: UInt64?) {
        guard !running else { throw AppFailure("A model import is already running.") }
        running = true
        defer { running = false }
        try await Task.detached {
            try RuntimeIntegrity.verify(root)
        }.value
        try Task.checkCancellation()
        guard let script = Bundle.main.url(forResource: "StudioImport", withExtension: "py") else {
            throw AppFailure("Missing model importer.")
        }
        if selection.nativeMLX {
            guard let helper = Bundle.main.resourceURL?.appending(path: "Distribution/MLX.py") else {
                throw AppFailure("Missing MLX-LM installer.")
            }
            let home = LocalInstallation.home
            let result = try await execute(root: root, arguments: [
                helper.path, "install", "--home", home.appending(path: "Providers").path,
                "--cache", home.appending(path: "ProviderDownloads").path
            ] + (selection.allowProviderDownload ? ["--download"] : []))
            struct Ready: Decodable { let ready: Bool }
            guard (try? JSONDecoder().decode(Ready.self, from: Data(result.utf8)))?.ready == true else {
                throw AppFailure("MLX-LM could not be verified. Check available space and your connection.")
            }
        }
        let shelf = StudioFiles.models
        guard shelf.path == shelf.resolvingSymlinksInPath().path else { throw HubError.unsafeDestination }
        try FileManager.default.createDirectory(at: shelf, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let lease = try StudioFiles.reserveDirectory(shelf)
        defer { lease.releaseLock() }
        let last = try await execute(root: root, arguments: [
            script.path, selection.source.path, selection.nativeMLX ? "--mlx-lm" : selection.draft?.path ?? "-",
            root.appending(path: "runtime").path
        ])
        let fields = last.split(separator: " ")
        guard (2...3).contains(fields.count), fields[0] == "IMPORTED", StudioFiles.isDigest(String(fields[1]))
        else { throw AppFailure("No verified model was returned.") }
        return (String(fields[1]), fields.count == 3 ? UInt64(fields[2]) : nil)
    }

    private func execute(root: URL, arguments: [String]) async throws -> String {
        try Task.checkCancellation()
        let worker = Process()
        let pipe = Pipe()
        worker.executableURL = root.appending(path: "runtime/python/bin/python3")
        worker.arguments = ["-I", "-B"] + arguments
        worker.environment = [
            "PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory(), "HF_HUB_OFFLINE": "1",
            "TMPDIR": NSTemporaryDirectory(),
            "SPLASH_DATA_DIR": StudioFiles.root.appending(path: "Intake").path,
        ]
        worker.standardOutput = pipe
        worker.standardError = FileHandle.nullDevice
        try worker.run()
        self.importer = worker
        defer {
            cancel()
            self.importer = nil
        }
        var last = ""
        for try await line in pipe.fileHandleForReading.bytes.lines {
            try Task.checkCancellation()
            last = line
        }
        while worker.isRunning { try await Task.sleep(for: .milliseconds(50)) }
        try Task.checkCancellation()
        guard worker.terminationStatus == 0 else {
            throw AppFailure(
                last.isEmpty
                    ? "Model import failed. Verify the format and available disk space." : last)
        }
        return last
    }
}
