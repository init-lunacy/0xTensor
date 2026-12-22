import Foundation
import Testing

@testable import MaxPlus

private let sampleModel = HubModel(id: "sample/chat", revision: String(repeating: "a", count: 40))
private func weight(_ path: String, size: Int64 = 1 << 30) -> HubFile {
    .init(path: path, bytes: size, sha256: String(repeating: "b", count: 64))
}

@Test func catalogRejectsAuxiliaryFilesAndAmbiguousVariants() {
    let detail = HubDetail(
        model: sampleModel,
        files: [
            weight("model.gguf"), weight("mmproj-F16.gguf"), weight("model-00001-of-00002.gguf"),
            weight("adapter.gguf"), weight("../outside.gguf"),
        ], card: "")
    #expect(ModelPackage.variants(detail).map(\.name) == ["model.gguf"])
    let bad = ModelPackage(
        model: sampleModel, format: .gguf, files: [weight("a.gguf"), weight("b.gguf")])
    #expect(!bad.valid)
    let gated = HubDetail(
        model: HubModel(id: "sample/private", gated: true), files: [weight("data.gguf")], card: "")
    #expect(ModelPackage.variants(gated).isEmpty)
}

@Test func catalogRespectsDiskMetalThermalsAndAdapterAvailability() {
    let variant = ModelPackage(
        model: sampleModel, format: .gguf, files: [weight("text.gguf", size: 4 << 30)])
    func fit(
        memory: Int64 = 32, metal: Int64 = 24, free: Int64 = 50, llama: Bool = true, hot: Bool = false
    ) -> ModelFit.Level {
        ModelFit.assess(
            variant,
            mac: .init(
                memory: memory << 30, metal: metal << 30, free: free << 30, llama: llama, hot: hot),
            coreNeeded: true
        ).level
    }
    #expect(fit() == .recommended)
    #expect(fit(metal: 4) == .unsupported)
    #expect(fit(memory: 6) == .unsupported)
    #expect(fit(free: 7) == .unsupported)
    #expect(fit(llama: false) == .unsupported)
    #expect(fit(hot: true) == .constrained)
}

@Test func nativeMLXHasIndependentAdmissionAndReplay() throws {
    var model = sampleModel
    model.tags = ["mlx"]
    let options = ModelPackage.variants(
        .init(
            model: model, files: [weight("config.json", size: 54), weight("model.safetensors")], card: ""
        ))
    #expect(Set(options.map(\.format)) == [.mlx, .nativeMLX])
    #expect(Set(options.map(\.id)).count == 2)
    let asset = ModelAsset(
        id: String(repeating: "d", count: 64), family: "MLX-LM", gguf: false,
        splash: false, nvfp4: false, recurrent: false)
    for route in [Routing.apex, .greedy, .finite, .repair] {
        var profile = Profile(routing: route)
        profile.deployment = Deployment(source: .imported(asset), backend: .mlxLM)
        #expect(profile.nativeTextOnly && !profile.allowsMedia)
        try profile.deployment?.validate(profile)
        #expect(try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(profile)) == profile)
    }
    #expect(!StudioBackend.stock.adapter.accepts(.imported(asset)))
}

/// A disposable import shelf; no vault, runtime, provider, or campaign database.
private func catalogFixture(in root: URL, family: String = "MLX-LM") throws -> ModelAsset {
    let config = Data("{}".utf8)
    let weights = Data([0, 1, 2, 3])
    let manifest: [String: Any] = [
        "family": family, "gguf": false, "splash": false, "nvfp4": false, "recurrent": false,
        "files": [
            "target/config.json": ["bytes": config.count, "sha": StudioFiles.digest(config)],
            "target/model.safetensors": ["bytes": weights.count, "sha": StudioFiles.digest(weights)],
        ],
    ]
    let data = try JSONSerialization.data(withJSONObject: manifest, options: .sortedKeys)
    let directory = root.appending(path: StudioFiles.digest(data))
    try FileManager.default.createDirectory(at: directory.appending(path: "target"), withIntermediateDirectories: true)
    try data.write(to: directory.appending(path: "asset.json"))
    try config.write(to: directory.appending(path: "target/config.json"))
    try weights.write(to: directory.appending(path: "target/model.safetensors"))
    return try ModelAsset.load(directory)
}

@MainActor @Test func catalogRefreshOwnsVerifiedImportsWithoutCampaignHistory() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "Catalog-" + UUID().uuidString)
    let suite = "CatalogTests-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer {
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: suite)
    }
    let first = try catalogFixture(in: root)
    let broken = root.appending(path: String(repeating: "a", count: 64))
    try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
    try Data("invalid manifest".utf8).write(to: broken.appending(path: "asset.json"))
    let catalog = ModelCatalog(defaults: defaults, importsFolder: root)
    await catalog.refreshImports()
    #expect(catalog.imports == [first])
    #expect(catalog.receipts.isEmpty)
    #expect(!catalog.busy && !catalog.importing)
    #expect(catalog.issue == nil)
    // Same-length config tampering must disappear from the verified shelf.
    try Data("[]".utf8).write(to: root.appending(path: first.id).appending(path: "target/config.json"))
    await catalog.refreshImports()
    #expect(catalog.imports.isEmpty)
}

@MainActor @Test func catalogRefreshPreservesInventoryOnUnreadableShelfAndHandlesFirstInstall() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "Catalog-" + UUID().uuidString)
    let suite = "CatalogTests-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer {
        try? FileManager.default.removeItem(at: root)
        defaults.removePersistentDomain(forName: suite)
    }
    let catalog = ModelCatalog(defaults: defaults, importsFolder: root)
    await catalog.refreshImports()
    #expect(catalog.imports.isEmpty && catalog.issue == nil)
    let asset = try catalogFixture(in: root)
    await catalog.refreshImports()
    #expect(catalog.imports == [asset])
    try FileManager.default.removeItem(at: root)
    try Data("not a directory".utf8).write(to: root)
    await catalog.refreshImports()
    #expect(catalog.imports == [asset])
    #expect(catalog.issue != nil)
}

@MainActor @Test func localMLXSelectionNeedsNoDraftAndDefaultsToOfflineProvider() {
    let source = URL(fileURLWithPath: "/fixture/model")
    let offline = ModelImport.Selection(source: source, draft: nil, nativeMLX: true)
    #expect(offline.nativeMLX && offline.draft == nil)
    #expect(!offline.allowProviderDownload)
    let approved = ModelImport.Selection(source: source, draft: nil, nativeMLX: true, allowProviderDownload: true)
    #expect(approved.allowProviderDownload && approved.draft == nil)
}

@Test func engineChoicePreservesDefaultAndRejectsInvalidExplicitChoices() throws {
    let local = StudioSource.installed(.focus)
    let engines: [StudioBackend] = [.tuned, .stock]
    let standard = try EngineChoice.resolve(local, available: engines)
    #expect(standard.backend == .tuned)
    #expect(standard.profile(for: local) == Profile())
    let stock = try EngineChoice.resolve(local, available: engines, requested: .stock)
    #expect(stock.profile(for: local) == Profile(runtime: .stock))
    #expect(stock.profile(for: local).key != standard.profile(for: local).key)
    let last = try EngineChoice.resolve(local, available: engines, verified: .stock)
    #expect(last.backend == .stock)
    let explicit = try EngineChoice.resolve(local, available: engines, requested: .tuned, verified: .stock)
    #expect(explicit.backend == .tuned)
    #expect(throws: AppFailure.self) {
        try EngineChoice.resolve(local, available: [.tuned], requested: .stock)
    }
    #expect(throws: AppFailure.self) {
        try EngineChoice.resolve(local, available: StudioBackend.allCases, requested: .mlxLM)
    }
    let mlx = StudioSource.imported(ModelAsset(id: String(repeating: "a", count: 64),
        family: "MLX-LM", gguf: false, splash: false, nvfp4: false, recurrent: false))
    let native = try EngineChoice.resolve(mlx, available: StudioBackend.allCases, verified: .stock)
    #expect(native.textOnly && native.backend == .mlxLM)
    #expect(throws: AppFailure.self) {
        try EngineChoice.resolve(mlx, available: [.mlxLM], context: 8193)
    }
}

@Test func discardOnlyTouchesThisTransfersRecognizedFiles() throws {
    let manager = FileManager.default
    let base = URL.temporaryDirectory.resolvingSymlinksInPath().appending(path: UUID().uuidString)
    defer { try? manager.removeItem(at: base) }
    let file = weight("tiny.gguf", size: 4)
    let package = ModelPackage(model: sampleModel, format: .gguf, files: [file])
    let folder = base.appending(path: package.id)
    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    let partial = HubDisk.partialURL(file: file, model: sampleModel, folder: folder)
    let unrelated = folder.appending(path: "notes.txt")
    try Data([1, 2]).write(to: partial)
    try Data([9]).write(to: unrelated)
    #expect(throws: HubError.self) { try HubDisk.clearTransfer(package, in: folder) }
    #expect(try Data(contentsOf: unrelated) == Data([9]))
    #expect(try Data(contentsOf: partial) == Data([1, 2]))
    try manager.removeItem(at: unrelated)
    let locked = try HubDisk.open(partial, create: false)
    #expect(throws: HubError.self) { try HubDisk.clearTransfer(package, in: folder) }
    locked.releaseLock()
    try HubDisk.clearTransfer(package, in: folder)
    #expect(!manager.fileExists(atPath: folder.path))
}

@Test func restoredTransferCountsOnlyKnownBytesAndChecksRemainingSpace() throws {
    let manager = FileManager.default
    let base = URL.temporaryDirectory.resolvingSymlinksInPath().appending(path: UUID().uuidString)
    defer { try? manager.removeItem(at: base) }
    let files = [weight("config.json", size: 3), weight("model.safetensors", size: 20)]
    let package = ModelPackage(model: sampleModel, format: .nativeMLX, files: files)
    let folder = base.appending(path: package.id)
    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data([1,2,3]).write(to: folder.appending(path: "config.json"))
    let partial = HubDisk.partialURL(file: files[1], model: sampleModel, folder: folder)
    try Data(repeating: 1, count: 8).write(to: partial)
    let staged = try HubDisk.stagedBytes(package, in: folder)
    #expect(staged == 11)
    let mac = MacCapacity(memory: 16 << 30, metal: 12 << 30, free: (512 << 20) + 12, llama: true, hot: false, mlx: true)
    #expect(!ModelFit.assess(package, mac: mac, coreNeeded: false).fits)
    #expect(ModelFit.assess(package, mac: mac, coreNeeded: false, staged: staged).fits)
    #expect(!ModelFit.assess(package, mac: mac, coreNeeded: true, staged: staged).fits)
    let lease = try StudioFiles.reserveDirectory(folder)
    #expect(throws: HubError.self) { try HubDisk.clearTransfer(package, in: folder) }
    lease.releaseLock()
    try manager.linkItem(at: partial, to: base.appending(path: "outside"))
    #expect(throws: HubError.self) { try HubDisk.stagedBytes(package, in: folder) }
    #expect(throws: HubError.self) { try HubDisk.clearTransfer(package, in: folder) }
    #expect(try Data(contentsOf: partial).count == 8)
}

@MainActor @Test func relaunchRestoresProgressAndRejectsStaleDiscard() async throws {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    let manager = FileManager.default
    let base = URL.temporaryDirectory.resolvingSymlinksInPath().appending(path: UUID().uuidString)
    defer { try? manager.removeItem(at: base) }
    let file = weight("model.gguf", size: 10)
    let package = ModelPackage(model: sampleModel, format: .gguf, files: [file])
    let folder = base.appending(path: package.id)
    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    let partial = HubDisk.partialURL(file: file, model: sampleModel, folder: folder)
    try Data([2, 3]).write(to: partial)
    defaults.set(try JSONEncoder().encode(package), forKey: "hub.pending.v1")
    let catalog = ModelCatalog(defaults: defaults, stagingFolder: base)
    await catalog.refreshTransfer()
    #expect(catalog.progress == 2)
    let other = ModelPackage(model: sampleModel, format: .gguf, files: [weight(file.path, size: 11)])
    #expect(package.id == other.id)
    catalog.discard(other)
    #expect(catalog.pending == package)
    defaults.set(try JSONEncoder().encode(other), forKey: "hub.pending.v1")
    catalog.discard(package)
    #expect(try Data(contentsOf: partial) == Data([2, 3]))
    defaults.set(try JSONEncoder().encode(package), forKey: "hub.pending.v1")
    catalog.discard(package)
    #expect(catalog.pending == nil && catalog.progress == 0)
    #expect(!manager.fileExists(atPath: folder.path))
}

@Test func removalProtectsRollbackAndBusyOrUnrecognizedFiles() throws {
    let manager = FileManager.default
    let shelf = URL.temporaryDirectory.resolvingSymlinksInPath().appending(path: UUID().uuidString)
    defer { try? manager.removeItem(at: shelf) }
    let bytes = Data("disposable GGUF fixture".utf8)
    let hash = StudioFiles.digest(bytes)
    let file = HubFile(path: "tiny.gguf", bytes: Int64(bytes.count), sha256: hash)
    let package = ModelPackage(model: sampleModel, format: .gguf, files: [file])
    let manifest: [String: Any] = [
        "family": "GGUF", "gguf": true, "splash": false, "nvfp4": false, "recurrent": false,
        "files": ["model.gguf": ["bytes": bytes.count, "sha": hash]],
    ]
    let data = try JSONSerialization.data(withJSONObject: manifest, options: .sortedKeys)
    let id = StudioFiles.digest(data)
    let folder = shelf.appending(path: id)
    let model = folder.appending(path: "model.gguf")
    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    try data.write(to: folder.appending(path: "asset.json"))
    try bytes.write(to: model)
    let asset = try ModelAsset.load(folder)
    var conflicting = file
    conflicting.sha256 = String(repeating: "0", count: 64)
    #expect(throws: HubError.self) { try ModelAsset.load(folder, expectedGGUF: conflicting) }
    var receipt = ModelReceipt(package: package, id: id)
    #expect(LibraryRemoval(asset, receipts: [receipt]) == nil)
    receipt.createdDirectory = (try manager.attributesOfItem(atPath: folder.path)[.systemFileNumber] as? NSNumber)?.uint64Value
    #expect(LibraryRemoval(asset, receipts: [receipt, receipt]) == nil)
    #expect(LibraryRemoval(asset, receipts: []) == nil)
    let removal = try #require(LibraryRemoval(asset, receipts: [receipt]))
    let inactive = ModelSelection(profile: Profile(), effort: .auto)
    let current = ModelSelection(profile: try EngineChoice.resolve(.imported(asset), available: [.llama])
        .profile(for: .imported(asset)), effort: .auto)
    #expect(!removal.allowed(in: .init(current: current)))
    #expect(!removal.allowed(in: .init(current: inactive, previous: current)))
    let interrupted = SelectionRecord(current: inactive, pending: .init(
        previous: inactive, wasOnline: true, target: current, runID: nil, reverting: false))
    #expect(interrupted.pending != nil)
    let mayRemoveDuringSwitch = removal.allowed(in: interrupted)
    #expect(mayRemoveDuringSwitch == false)
    #expect(removal.allowed(in: .init(current: inactive)))
    let selections = SelectionStore(url: shelf.appending(path: "Selection.json"),
        defaults: UserDefaults(suiteName: UUID().uuidString)!)
    let backup = shelf.appending(path: "Selection-test.backup")
    try JSONEncoder().encode(SelectionRecord(current: inactive)).write(to: selections.url)
    try JSONEncoder().encode(SelectionRecord(current: current)).write(to: backup)
    #expect(throws: (any Error).self) { try removal.checkSelection(selections) }
    try Data("unknown".utf8).write(to: backup)
    #expect(throws: (any Error).self) { try removal.checkSelection(selections) }
    try manager.removeItem(at: backup)
    try removal.checkSelection(selections)
    let verified = try removal.verify(in: shelf)
    try verified.checkUnchanged()
    let other = folder.appending(path: "extra")
    try bytes.write(to: other)
    #expect(throws: (any Error).self) { try verified.checkUnchanged() }
    try manager.removeItem(at: other)
    let reader = try FileHandle(forReadingFrom: model)
    #expect(throws: (any Error).self) { try verified.checkUnchanged() }
    try reader.close()
    let link = shelf.appending(path: "linked")
    try manager.linkItem(at: model, to: link)
    #expect(throws: (any Error).self) { try removal.verify(in: shelf) }
    try manager.removeItem(at: link)
    try Data(repeating: 99, count: bytes.count).write(to: model, options: .atomic)
    #expect(throws: (any Error).self) { try verified.checkUnchanged() }
    #expect(throws: (any Error).self) { try removal.verify(in: shelf) }
    try manager.removeItem(at: model)
    try bytes.write(to: link)
    try manager.createSymbolicLink(at: model, withDestinationURL: link)
    #expect(throws: (any Error).self) { try removal.verify(in: shelf) }
    #expect(try Data(contentsOf: link) == bytes)
}

@Test func unavailableProviderCannotBeRecommendedBeforeDownload() {
    let package = ModelPackage(model: sampleModel, format: .nativeMLX,
        files: [weight("config.json", size: 3), weight("model.safetensors")])
    var capacity = MacCapacity(memory: 16 << 30, metal: 12 << 30, free: 32 << 30,
                               llama: true, hot: false, mlx: false)
    #expect(!ModelFit.assess(package, mac: capacity, coreNeeded: false).fits)
    capacity.mlx = true
    #expect(ModelFit.assess(package, mac: capacity, coreNeeded: false).fits)
}

@MainActor @Test func publicRequestsDoNotReadTheConnectedKeychainAccount() throws {
    let name = "anonymous-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(true, forKey: "hub.connected")
    let request = try ModelCatalog(defaults: defaults).client(restricted: false)
        .request(URL(string: "https://huggingface.co/api/models")!)
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
}

@Test func stagedTransferCannotBeClearedWithAnotherFoldersLease() throws {
    let manager = FileManager.default
    let base = URL.temporaryDirectory.resolvingSymlinksInPath().appending(path: UUID().uuidString)
    defer { try? manager.removeItem(at: base) }
    let package = ModelPackage(model: sampleModel, format: .gguf, files: [weight("tiny.gguf", size: 1)])
    let folder = base.appending(path: package.id)
    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appending(path: package.name)
    try Data([1]).write(to: file)
    let other = try StudioFiles.reserveDirectory(base)
    defer { other.releaseLock() }
    #expect(throws: HubError.self) { try HubDisk.clearTransfer(package, in: folder, holding: other) }
    #expect(try Data(contentsOf: file) == Data([1]))
    let held = try StudioFiles.reserveDirectory(folder)
    defer { held.releaseLock() }
    try HubDisk.clearTransfer(package, in: folder, holding: held)
    #expect(!manager.fileExists(atPath: folder.path))
}
