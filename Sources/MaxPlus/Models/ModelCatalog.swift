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
    var testedEngine: StudioBackend?
    var runtimeID: String?
    // Only a newly published Hub copy has this provenance. Reuse grants no removal rights.
    var createdDirectory: UInt64?

    func verifiedEngine(for source: StudioSource, root: URL) -> StudioBackend? {
        guard id == source.id, checked != nil, checkedOn == StudioHardware.chip,
              let testedEngine, let runtimeID,
              runtimeID == RuntimeIntegrity.evidenceID(root, backend: testedEngine) else { return nil }
        return testedEngine
    }
}

@MainActor @Observable final class ModelCatalog {
    private(set) var receipts: [ModelReceipt] = []
    private(set) var pending: ModelPackage?
    private(set) var progress: Int64 = 0
    private(set) var status = ""
    private(set) var previousProfile: Profile?
    private(set) var targetName: String?
    var switching: Bool { targetName != nil }
    private(set) var verifiedSwitches = 0
    private(set) var downloading = false
    private(set) var importing = false
    private(set) var removing = false
    private(set) var imports: [ModelAsset] = []
    @ObservationIgnored private var refreshID = UUID()
    @ObservationIgnored private let importsFolder: URL
    @ObservationIgnored private let stagingFolder: URL
    var issue: String?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var transferID: UUID?
    @ObservationIgnored private let importer = ModelImport()
    @ObservationIgnored private let defaults: UserDefaults
    private let queueKey = "hub.pending.v1"
    private let receiptKey = "hub.imports.v1"
    var busy: Bool { downloading || importing || removing || switching }

    init(defaults: UserDefaults = .standard, importsFolder: URL = StudioFiles.models,
         stagingFolder: URL = LocalInstallation.home.appending(path: "Hub")) {
        self.stagingFolder = stagingFolder
        self.importsFolder = importsFolder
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

    func client(restricted: Bool) throws -> HubClient {
        guard restricted, defaults.bool(forKey: "hub.connected") else { return HubClient() }
        guard let token = try HubAccess.read(), !token.isEmpty else {
            throw AppFailure("Reconnect your Hugging Face read token in Models.")
        }
        return HubClient(token: token)
    }

    private func save(_ receipts: [ModelReceipt]) throws {
        let data = try JSONEncoder().encode(receipts)
        defaults.set(data, forKey: receiptKey)
        guard defaults.data(forKey: receiptKey) == data else {
            throw AppFailure("Could not save model details. The downloaded files were kept.")
        }
    }

    func pause() {
        guard downloading || importing || removing else { return }
        job?.cancel()
        importer.cancel()
    }

    private func staging(_ package: ModelPackage) throws -> URL {
        let folder = stagingFolder.appending(path: package.id, directoryHint: .isDirectory)
        guard folder.resolvingSymlinksInPath().path == folder.path else {
            throw HubError.unsafeDestination
        }
        return folder
    }

    private var queued: ModelPackage? {
        defaults.data(forKey: queueKey).flatMap { try? JSONDecoder().decode(ModelPackage.self, from: $0) }
    }

    func refreshTransfer() async {
        guard let pending, !busy else { return }
        do {
            let folder = try staging(pending)
            let bytes = try await Task.detached(priority: .utility) {
                try HubDisk.stagedBytes(pending, in: folder)
            }.value
            guard !busy, self.pending == pending, !Task.isCancelled else { return }
            progress = bytes
        } catch {
            if !busy, self.pending == pending, !Task.isCancelled { issue = error.localizedDescription }
        }
    }

    func discard(_ reviewed: ModelPackage) {
        guard let pending, !busy, pending == reviewed else { return }
        guard queued == reviewed else {
            issue = "The saved transfer changed. Reopen 0xTensor before discarding anything."
            return
        }
        do {
            let folder = try staging(pending)
            if FileManager.default.fileExists(atPath: folder.path) {
                try HubDisk.clearTransfer(pending, in: folder)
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
            pending == nil || pending == package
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
        guard !busy, !store.setup.running, !store.locked, !store.changingEngine,
              pending == nil || pending == package else { return }
        guard queued == pending else {
            issue = "The saved transfer changed. Reopen 0xTensor before resuming."
            return
        }
        guard let encoded = try? JSONEncoder().encode(package) else {
            issue = "Could not save this download. Review the selected files."
            return
        }
        let id = UUID()
        defaults.set(encoded, forKey: queueKey)
        guard queued == package else {
            issue = "Could not save this transfer. No download started."
            return
        }
        transferID = id
        store.presence.begin(id: id, category: .catalog)
        pending = package
        downloading = true
        issue = nil
        status = "Checking local files…"
        job = Task {
            var outcome = PresenceOutcome.failed
            defer {
                store.presence.finish(id: id, outcome: outcome)
                transferID = nil
                downloading = false
                job = nil
            }
            do {
                let folder = try staging(package)
                try FileManager.default.createDirectory(
                    at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
                )
                let lease = try StudioFiles.reserveDirectory(folder)
                defer { lease.releaseLock() }
                let saved = try await Task.detached(priority: .utility) {
                    try HubDisk.stagedBytes(package, in: folder)
                }.value
                try Task.checkCancellation()
                progress = saved
                store.presence.update(id: id, progress: Double(saved) / Double(package.bytes))
                let fit = ModelFit.assess(package, mac: .current,
                    coreNeeded: !LocalInstallation.hasCore && !LocalInstallation.hasFull, staged: saved)
                guard fit.fits else { throw AppFailure(fit.reason) }
                guard !store.locked, queued == package else { throw CancellationError() }
                let client = try client(restricted: package.model.gated)
                status = "Preparing local runtime…"
                let root = store.engine.standalone ? try await store.setup.prepareCore() : store.engine.root
                try Task.checkCancellation()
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
                try Task.checkCancellation()
                guard !store.locked else { throw CancellationError() }
                let (key, created) = try await importer.run(
                    .init(source: source, draft: draft, nativeMLX: package.format == .nativeMLX,
                          allowProviderDownload: package.format == .nativeMLX),
                    root: root)
                guard StudioFiles.isDigest(key) else { throw HubError.integrity }
                let shelf = importsFolder
                let asset = try await Task.detached {
                    try ModelAsset.load(shelf.appending(path: key))
                }.value
                guard !StudioHardware.availability(.imported(asset)).isEmpty else {
                    throw AppFailure("No compatible engine is available for this import.")
                }
                try Task.checkCancellation()
                guard !store.locked else { throw CancellationError() }
                guard queued == package else { throw AppFailure("The saved transfer changed. Files were kept.") }
                let updated = [ModelReceipt(package: package, id: key, createdDirectory: created)]
                    + receipts.filter { $0.id != key }
                try save(updated)
                receipts = updated
                pending = nil
                defaults.removeObject(forKey: queueKey)
                do { try HubDisk.clearTransfer(package, in: folder, holding: lease) }
                catch { issue = "Installed. Unrecognized or busy staging files were kept." }
                status = "Installed in Library"
                outcome = .succeeded
                await refreshImports()
                store.phone.settings.refresh(store)
            } catch {
                if let folder = try? staging(package) {
                    progress = (try? await Task.detached { try HubDisk.stagedBytes(package, in: folder) }.value) ?? 0
                }
                if Task.isCancelled || error is CancellationError {
                    status = "Paused"
                    outcome = .cancelled
                } else {
                    issue = error.localizedDescription
                    status = "Download needs attention"
                }
            }
        }
    }

    /// Scan only the immutable import shelf, without opening campaign history.
    func refreshImports() async {
        let id = UUID()
        refreshID = id
        let folder = importsFolder
        do {
            let found = try await Task.detached {
                let folders: [URL]
                do {
                    folders = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                } catch let error as NSError where error.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code) && !FileManager.default.fileExists(atPath: folder.path) {
                    return [ModelAsset]()
                }
                // Directory enumeration may expand /var to /private/var. Rebuild
                // only digest names under the trusted shelf, keeping symlink checks intact.
                return folders.map(\.lastPathComponent).filter(StudioFiles.isDigest)
                    .compactMap { try? ModelAsset.load(folder.appending(path: $0)) }
                    .sorted { $0.id < $1.id }
            }.value
            guard refreshID == id, !Task.isCancelled else { return }
            imports = found
        } catch {
            guard refreshID == id, !Task.isCancelled else { return }
            issue = "The model Library could not be read. Check access and try again."
        }
    }

    func importModel(in store: Workspace, selected: ((ModelAsset) -> Void)? = nil) {
        func permitted() -> Bool {
            !busy && store.canChangeEngine
        }
        guard permitted(), let selection = ModelImport.choose() else { return }
        // Native pickers run a nested event loop. Recheck before any effects.
        guard permitted() else { return }
        if store.engine.standalone && !LocalInstallation.hasCore && !LocalInstallation.hasFull {
            let consent = NSAlert()
            consent.messageText = "Download the local runtime?"
            consent.informativeText = "Importing needs the verified shared runtime. Your model files stay on this Mac."
            consent.addButton(withTitle: "Download and import")
            consent.addButton(withTitle: "Cancel")
            guard consent.runModal() == .alertFirstButtonReturn, permitted() else { return }
        }
        let id = UUID()
        importing = true
        issue = nil
        status = "Verifying local model files…"
        store.presence.begin(id: id, category: .catalog)
        job = Task {
            var outcome = PresenceOutcome.failed
            defer {
                importing = false
                job = nil
                store.presence.finish(id: id, outcome: outcome)
            }
            do {
                let root = store.engine.standalone ? try await store.setup.prepareCore() : store.engine.root
                try Task.checkCancellation()
                guard !store.locked else { throw CancellationError() }
                let (key, _) = try await importer.run(selection, root: root)
                try Task.checkCancellation()
                guard !store.locked else { throw CancellationError() }
                await refreshImports()
                try Task.checkCancellation()
                guard !store.locked else { throw CancellationError() }
                guard let asset = imports.first(where: { $0.id == key }) else {
                    throw AppFailure("Cannot read imported model.")
                }
                store.phone.settings.refresh(store)
                status = "Imported " + asset.family
                selected?(asset)
                outcome = .succeeded
            } catch {
                if Task.isCancelled || store.locked {
                    status = "Import cancelled. Your source files are unchanged."
                    outcome = .cancelled
                } else {
                    issue = error.localizedDescription
                    status = "Import needs attention"
                }
            }
        }
    }

    func moveToTrash(_ request: LibraryRemoval, in store: Workspace) {
        guard store.canChangeEngine, pending == nil, imports.contains(request.asset),
              store.recoveryIssue == nil, importsFolder == StudioFiles.models else { return }
        issue = nil
        removing = true
        status = "Checking the local copy…"
        let shelf = importsFolder
        job = Task {
            defer { removing = false; job = nil; status = "" }
            do {
                let lease = try StudioFiles.reserveDirectory(shelf)
                defer { lease.releaseLock() }
                let check = Task.detached(priority: .utility) {
                    try request.verify(in: shelf)
                }
                let verified = try await withTaskCancellationHandler {
                    try await check.value
                } onCancel: { check.cancel() }
                try Task.checkCancellation()
                let selection = try store.selections.reserve()
                defer { try? selection.close() }
                guard !store.locked, !store.closing, store.recoveryIssue == nil,
                      !store.changingEngine, !store.setup.running, !store.busy,
                      store.engine.profile.deployment?.source.id != request.asset.id,
                      defaults.data(forKey: queueKey) == nil,
                      let data = defaults.data(forKey: receiptKey),
                      let saved = try? JSONDecoder().decode([ModelReceipt].self, from: data),
                      LibraryRemoval(request.asset, receipts: saved) == request
                else { throw AppFailure("The model is in use or its records changed. Files were kept.") }
                try request.checkSelection(store.selections)
                try verified.checkUnchanged()
                try FileManager.default.trashItem(at: verified.folder, resultingItemURL: nil)
                // Keep the receipt for Finder restoration. Only the on-disk shelf supplies launchable models.
                refreshID = UUID()
                imports.removeAll { $0.id == request.asset.id }
                store.phone.settings.refresh(store)
                store.toast("Local copy moved to Trash")
            } catch is CancellationError {
                return
            } catch {
                issue = error.localizedDescription
            }
        }
    }

    func cancelSwitch() {
        if switching { job?.cancel() }
    }

    @discardableResult
    func testAndUse(_ source: StudioSource, in store: Workspace, backend: StudioBackend? = nil,
                    peer: PhoneLink? = nil, recovery: Bool = false) -> Bool {
        let engine = store.engine
        guard store.canChangeEngine, !store.hasPendingSave, store.ready || engine.standalone,
              !engine.online || engine.owns, !recovery || (peer == nil && !engine.online && store.recoveryIssue != nil),
              store.recoveryIssue == nil || recovery else {
            issue = "Finish active work or restore the previous model before switching."
            return false
        }
        let initial = engine.standalone
        let previous = engine.profile
        let wasOnline = engine.online
        let permission = store.phone.settings.accessRevision
        let activeID = store.phoneModelID
        let selectedRoot = initial ? LocalInstallation.root : engine.root
        previousProfile = initial ? nil : previous
        targetName = source.asset == nil ? source.weights.displayName :
            receipts.first(where: { $0.id == source.id })?.package.model.id ?? source.title
        status = "Verifying local files…"
        issue = nil
        store.importing = true
        job = Task {
            defer {
                previousProfile = nil
                targetName = nil
                store.importing = false
                job = nil
            }
            @MainActor func authorize() throws {
                try Task.checkCancellation()
                guard !store.locked, !store.closing, !store.live.active, !store.busy else {
                    throw CancellationError()
                }
                if let peer {
                    try store.phone.settings.authorizeModelSwitch(
                        to: source.id, active: activeID, revision: permission,
                        peer: peer, authorizedPeer: store.phone.authorizedLink)
                }
            }
            do {
                let receipt = receipts.first { $0.id == source.id }
                let choice = try EngineChoice.resolve(source, available: StudioHardware.availability(source),
                    requested: backend, verified: receipt?.verifiedEngine(for: source, root: selectedRoot))
                let next = choice.profile(for: source)
                if wasOnline && next == previous && !recovery {
                    throw AppFailure("This configuration is already running.")
                }
                try RuntimeIntegrity.verifyRouter()
                try await Task.detached { try next.verifyModel(at: selectedRoot, thorough: true) }.value
                try authorize()
                guard engine.online == wasOnline, engine.profile == previous else { throw Listener.conflict }
                try await checkAndCommit(next, in: store, recovery: recovery, authorize: authorize)
                store.selections.defaults.removeObject(forKey: "setup.unverifiedStarter")
                store.selectionRecovered()
                store.mode = .local
                verifiedSwitches += 1
                status = "Ready"
                recordCheck(source, backend: choice.backend, engine: engine)
                if !initial && peer == nil { store.panel = nil }
                store.toast("Local reply verified")
            } catch {
                if engine.verifying {
                    do { try await engine.rejectCandidate() }
                    catch { store.requireRecovery(error) }
                }
                status = "Model test failed"
                if peer != nil { store.phone.modelProblem = "Model verification failed. Check the Mac before retrying." }
                issue = error.localizedDescription
                store.banner = issue
                store.noteInterruptedSwitch()
            }
        }
        return true
    }

    private func checkAndCommit(_ next: Profile, in store: Workspace, recovery: Bool,
                                authorize: @MainActor () throws -> Void) async throws {
        let engine = store.engine
        let initial = engine.standalone
        let previous = engine.profile
        let wasOnline = engine.online
        let change = store.verifiedSwitch
        let target = ModelSelection(profile: next, effort: store.defaultEffort)
        @MainActor func activate() async throws {
            status = "Loading model…"
            try await engine.activate(next, candidate: true)
        }
        @MainActor func probe() async throws {
            status = "Testing a short local reply…"
            try authorize()
            try engine.confirmCandidate(next)
            try await ChatClient.verifyLocalReply()
            try authorize()
            try engine.confirmCandidate(next)
        }
        if initial || recovery {
            try await change.replaceUnavailable(target: target, recovery: recovery) {
                if initial {
                    try await engine.connectInstallation(LocalInstallation.root, selected: next, candidate: true)
                }
                try authorize()
                try await activate()
                try await probe()
            } validate: {
                try authorize()
                try engine.confirmCandidate(next)
            }
        } else {
            let record = try store.selections.load()
            guard record.pending == nil, !wasOnline || record.current.profile == previous else {
                throw AppFailure("Restore the saved model before switching.")
            }
            try await change.apply(target: target, previous: record.current,
                wasOnline: wasOnline, runID: nil, validate: {
                    try authorize()
                    if engine.verifying { try engine.confirmCandidate(next) }
                    else {
                        guard try store.selections.load() == record, engine.online == wasOnline else {
                            throw AppFailure("The active model changed. Review the choice again.")
                        }
                    }
                }, activate: { _ in try await activate() }, check: probe, restore: { selection, online in
                    self.status = "Restoring previous model…"
                    try await store.restoreEngine(selection, online: online, privately: true)
                })
        }
    }

    private func recordCheck(_ source: StudioSource, backend: StudioBackend, engine: Engine) {
        if let index = receipts.firstIndex(where: { $0.id == source.id }) {
            receipts[index].checked = Date()
            receipts[index].checkedOn = StudioHardware.chip
            receipts[index].testedEngine = backend
            receipts[index].runtimeID = RuntimeIntegrity.evidenceID(engine.root, backend: backend)
            // A bounded text probe cannot establish decode throughput.
            receipts[index].tokensPerSecond = nil
            receipts[index].peakBytes = engine.stats.flatMap { Int64(exactly: $0.memory_actual.peak_bytes) }
            do { try save(receipts) }
            catch { issue = "Model ready. Could not save the test details." }
        }
    }
}
