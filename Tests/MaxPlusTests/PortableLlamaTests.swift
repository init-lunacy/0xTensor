import Foundation
import Testing
@testable import MaxPlus

@Test func PortableLlamaVerifiesExactInventoryAndSignedComponentDigests() throws {
    let temporary = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: temporary) }
    let folder = temporary.appending(path: "llama")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let server = folder.appending(path: "llama-server")
    let library = folder.appending(path: "libllama.dylib")
    let manifest = temporary.appending(path: "Llama.json")
    let serverData = Data("test executable".utf8), libraryData = Data("test library".utf8)
    try serverData.write(to: server)
    try libraryData.write(to: library)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: server.path)
    try JSONEncoder().encode([
        "llama-server": StudioFiles.digest(serverData), "libllama.dylib": StudioFiles.digest(libraryData),
    ]).write(to: manifest)
    try LlamaBackend.verifyComponents(folder: folder, manifest: manifest)
    try Data("changed library".utf8).write(to: library)
    #expect(throws: (any Error).self) { try LlamaBackend.verifyComponents(folder: folder, manifest: manifest) }
    try libraryData.write(to: library)
    try Data("unexpected plugin".utf8).write(to: folder.appending(path: "injected.dylib"))
    #expect(throws: (any Error).self) { try LlamaBackend.verifyComponents(folder: folder, manifest: manifest) }
    try FileManager.default.removeItem(at: folder.appending(path: "injected.dylib"))
    try FileManager.default.removeItem(at: library)
    try FileManager.default.createSymbolicLink(at: library, withDestinationURL: server)
    #expect(throws: (any Error).self) { try LlamaBackend.verifyComponents(folder: folder, manifest: manifest) }
}

@Test func PortableLlamaRejectsUnsafeManifestNamesAndMissingRuntime() throws {
    let temporary = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: temporary) }
    let server = temporary.appending(path: "llama-server")
    try Data().write(to: server)
    let manifest = temporary.appending(path: "Llama.json")
    try JSONEncoder().encode(["../llama-server": String(repeating: "0", count: 64)]).write(to: manifest)
    #expect(throws: (any Error).self) { try LlamaBackend.verifyComponents(folder: temporary, manifest: manifest) }
    #expect(throws: (any Error).self) {
        try LlamaBackend.verifyComponents(folder: temporary.appending(path: "missing"), manifest: manifest)
    }
}
