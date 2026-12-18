import Foundation
import Testing

/// Run the shipped guardian with a disposable launcher. Never touch a user's existing engine.
@Test func headlessServiceLifetime() async throws {
    let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    let dir = URL.temporaryDirectory.appending(path: "Max Plus fixture " + UUID().uuidString)
    let files = FileManager.default
    try files.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: dir) }
    let launcher = dir.appending(path: "Test Launcher.command")
    try """
    trap 'echo done > stopped; exit' TERM
    echo "$1" > started
    while true; do sleep 0.1; done
    """.write(to: launcher, atomically: true, encoding: .utf8)
    let guardian = Process()
    guardian.executableURL = URL(filePath: "/bin/zsh")
    guardian.currentDirectoryURL = dir
    guardian.arguments = [
        "-f", root.appending(path: "Resources/Guardian.zsh").path, launcher.lastPathComponent,
    ]
    try guardian.run()
    defer { if guardian.isRunning { guardian.terminate() } }
    let started = dir.appending(path: "started")
    for _ in 0..<60 {
        if files.fileExists(atPath: started.path) { break }
        try await Task.sleep(for: .milliseconds(50))
    }
    #expect(try String(contentsOf: started, encoding: .utf8) == "--headless\n")
    guardian.terminate()
    for _ in 0..<80 {
        if !guardian.isRunning { break }
        try await Task.sleep(for: .milliseconds(50))
    }
    #expect(!guardian.isRunning)
    #expect(files.fileExists(atPath: dir.appending(path: "stopped").path))
}
