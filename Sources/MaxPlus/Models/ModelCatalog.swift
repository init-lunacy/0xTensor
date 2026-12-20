import AppKit
import Observation

/// A receipt names the immutable local import. It never supplies a launch command.
struct ModelReceipt: Codable, Identifiable {
    let package: ModelPackage
    let id: String
    var checked: Date?
    var tokensPerSecond: Double?
    var peakBytes: Int64?
    var checkedOn: String?
}

@MainActor @Observable final class ModelCatalog {
    private(set) var receipts: [ModelReceipt] = []
    private(set) var pending: ModelPackage?
    private(set) var progress: Int64 = 0
    private(set) var status = ""
    private(set) var switching = false
    private(set) var downloading = false
    var issue: String?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var transferID: UUID?
    @ObservationIgnored private let importer = ModelImport()
    @ObservationIgnored private let defaults: UserDefaults
    private let queueKey = "hub.pending.v1"
    private let receiptKey = "hub.imports.v1"
    var busy: Bool { downloading || switching }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: queueKey),
            let saved = try? JSONDecoder().decode(ModelPackage.self, from: data), saved.valid
        {
            pending = saved
            status = "Paused"
        }
        if let data = defaults.data(forKey: receiptKey),
            let saved = try? JSONDecoder().decode([ModelReceipt].self, from: data)
        {
            receipts = saved.filter { StudioFiles.isDigest($0.id) && $0.package.valid }
        }
    }

    func client() throws -> HubClient {
        try HubClient(token: defaults.bool(forKey: "hub.connected") ? HubAccess.read() : nil)
    }

    private func save() { defaults.set(try? JSONEncoder().encode(receipts), forKey: receiptKey) }

    func pause() {
        guard downloading else { return }
        job?.cancel()
        importer.cancel()
    }

    private func staging(_ package: ModelPackage) throws -> URL {
        let base = LocalInstallation.home.appending(path: "Hub")
        let folder = base.appending(path: package.id, directoryHint: .isDirectory)
        guard folder.resolvingSymlinksInPath().path == folder.path else {
            throw HubError.unsafeDestination
        }
        return folder
    }

    func discard() {
        guard let pending, !busy else { return }
        do {
            let folder = try staging(pending)
            if FileManager.default.fileExists(atPath: folder.path) {
                try FileManager.default.removeItem(at: folder)
            }
            self.pending = nil
            defaults.removeObject(forKey: queueKey)
            issue = nil
            progress = 0
            status = ""
        } catch { issue = error.localizedDescription }
    }

    func download(_ package: ModelPackage, in store: Workspace) {
        guard package.valid, !busy, !store.setup.running, !store.locked,
            pending == nil || pending?.id == package.id
        else { return }
        var draft: URL?
        if package.format == .mlx {
            let picker = NSOpenPanel()
            picker.message = "Select the matching DFlash2 draft folder for this MLX checkpoint."
            picker.canChooseDirectories = true
            picker.canChooseFiles = false
            guard picker.runModal() == .OK, let url = picker.url else { return }
            draft = url
        }
        if pending == nil {
            let check = ModelFit.assess(
                package, mac: .current,
                coreNeeded: !LocalInstallation.hasCore && !LocalInstallation.hasFull)
            guard check.fits else {
                issue = check.reason
                return
            }
        }
        let id = UUID()
        transferID = id
        store.presence.begin(id: id, category: .catalog)
        pending = package
        defaults.set(try? JSONEncoder().encode(package), forKey: queueKey)
        downloading = true
        issue = nil
        progress = 0
        status = "Preparing local runtime…"
        job = Task {
            var outcome = PresenceOutcome.failed
            defer {
                store.presence.finish(id: id, outcome: outcome)
                transferID = nil
                downloading = false
                job = nil
            }
            do {
                let client = try client()
                let root =
                    store.engine.standalone ? try await store.setup.prepareCore() : store.engine.root
                try Task.checkCancellation()
                let folder = try staging(package)
                try FileManager.default.createDirectory(
                    at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
                )
                var done: Int64 = 0
                for file in package.files {
                    let offset = done
                    status = file.path
                    _ = try await client.download(file, model: package.model, folder: folder) { bytes in
                        Task { @MainActor [weak self] in
                            guard let self, self.transferID == id else { return }
                            self.progress = max(self.progress, min(package.bytes, offset + bytes))
                            store.presence.update(
                                id: id, progress: Double(self.progress) / Double(package.bytes))
                        }
                    }
                    done += file.bytes
                }
                try Task.checkCancellation()
                status =
                    package.format == .nativeMLX
                    ? "Verifying MLX-LM and model files…" : "Checking model and engine compatibility…"
                let source = package.format == .gguf ? folder.appending(path: package.name) : folder
                let key = try await importer.run(
                    .init(source: source, draft: draft, nativeMLX: package.format == .nativeMLX),
                    root: root)
                guard StudioFiles.isDigest(key) else { throw HubError.integrity }
                let asset = try await Task.detached {
                    try ModelAsset.load(StudioFiles.models.appending(path: key))
                }.value
                guard !StudioHardware.availability(.imported(asset)).isEmpty else {
                    throw AppFailure("No compatible engine is available for this import.")
                }
                receipts.removeAll { $0.id == key }
                receipts.insert(ModelReceipt(package: package, id: key), at: 0)
                save()
                pending = nil
                defaults.removeObject(forKey: queueKey)
                try? FileManager.default.removeItem(at: folder)
                status = "Installed in Library"
                outcome = .succeeded
                if !store.engine.standalone { await store.lab.studio.refresh() }
            } catch {
                if Task.isCancelled {
                    status = "Paused"
                    outcome = .cancelled
                } else {
                    issue = error.localizedDescription
                    status = "Download needs attention"
                }
            }
        }
    }

    func testAndUse(_ source: StudioSource, in store: Workspace) {
        guard !busy, !store.busy, !store.setup.running, !store.lab.running, !store.importing,
            !store.locked, !store.engine.loading
        else { return }
        let engine = store.engine
        let before = engine.profile
        let wasOnline = engine.online
        let initial = engine.standalone
        switching = true
        store.importing = true
        status = "Verifying local files…"
        issue = nil
        // Only a default baseline is selectable here. Autopilot winners use the protected gate.
        job = Task {
            defer {
                switching = false
                store.importing = false
                job = nil
            }
            do {
                var next = Profile(weights: source.weights)
                if let asset = source.asset {
                    let loaded = try await Task.detached {
                        try ModelAsset.load(asset.directory, thorough: true)
                    }.value
                    guard loaded == asset, let backend = StudioHardware.availability(source).first else {
                        throw AppFailure("Verify this model in the Library before loading it.")
                    }
                    next.routing = .apex
                    next.runtime = backend == .stock ? .stock : .tuned
                    next.deployment = Deployment(source: source, backend: backend)
                }
                guard !store.locked else { throw CancellationError() }
                try Task.checkCancellation()
                if initial {
                    try await engine.connectInstallation(LocalInstallation.root, selecting: next)
                }
                status = "Loading model…"
                try await engine.activate(next)
                status = "Testing a short local reply…"
                var plan = RequestPlan(
                    turns: [],
                    current: Turn(
                        question: "Reply with just the word Ready.", mode: .local, effort: .none))
                plan.runtime = next.runtime
                let response = try await ChatClient.generate(plan, vault: store.vault, root: engine.root)
                try Task.checkCancellation()
                guard !store.locked, engine.online, engine.profile == next else {
                    throw AppFailure("The active model changed during verification.")
                }
                if let index = receipts.firstIndex(where: { $0.id == source.id }) {
                    receipts[index].checked = Date()
                    receipts[index].checkedOn = StudioHardware.chip
                    receipts[index].tokensPerSecond = response.speed
                    receipts[index].peakBytes = engine.stats.flatMap {
                        Int64(exactly: $0.memory_actual.peak_bytes)
                    }
                    save()
                }
                next.remember()
                store.mode = .local
                store.lab.studio.select(source)
                status = "Ready"
                if !initial { store.panel = nil }
                store.toast("Local reply verified")
            } catch {
                let message = error.localizedDescription
                status = "Model test failed"
                issue = message
                if wasOnline && (!engine.online || engine.profile != before) {
                    do { try await engine.activate(before) } catch {
                        issue =
                            message + " Couldn’t restore the previous model. "
                            + error.localizedDescription
                    }
                } else if !wasOnline && engine.owns {
                    engine.stop()
                }
                store.banner = issue
            }
        }
    }
}
