import CryptoKit
import Darwin
import Foundation

enum Listener {
    static let conflict = AppFailure(
        "Another service is using the Max Plus ports. Stop the other build and try again.")
    private static func inspect(_ arguments: [String]) throws -> [String] {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(filePath: "/usr/sbin/lsof")
        task.arguments = ["-nP"] + arguments
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
    }
    static func hasListener() throws -> Bool {
        try !inspect(["-iTCP:8863", "-iTCP:8864", "-sTCP:LISTEN", "-Fp"]).isEmpty
    }
    /// Read the actual executable and working directory. The socket inventory above
    /// still checks for unexpected listeners on other interfaces and owners.
    static func identity(_ pid: Int32) throws -> (executable: String, cwd: String) {
        var bytes = [UInt8](repeating: 0, count: 4096)
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        let length = proc_pidpath(pid, &bytes, UInt32(bytes.count))
        guard length > 0, Int(length) < bytes.count,
            proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size
        else { throw conflict }
        let dir = withUnsafeBytes(of: &info.pvi_cdir.vip_path) {
            String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        return (String(decoding: bytes.prefix(Int(length)), as: UTF8.self), dir)
    }

    static func verify(at root: URL, runtime: RuntimeChoice = .tuned) throws {
        let rows = try inspect(["-iTCP:8863", "-iTCP:8864", "-sTCP:LISTEN", "-Fpun"])
        let pids = rows.filter { $0.hasPrefix("p") }.map { String($0.dropFirst()) }
        let users = rows.filter { $0.hasPrefix("u") }
        guard pids.count == 2, users.count == 2, users.allSatisfy({ $0 == "u\(getuid())" }),
            Set(rows.filter { $0.hasPrefix("n") }) == ["n127.0.0.1:8863", "n127.0.0.1:8864"]
        else { throw conflict }
        guard Set(pids).count == 2 else { throw conflict }
        let actual = try pids.map { value in
            guard let pid = Int32(value), pid > 0 else { throw conflict }
            return try identity(pid)
        }
        let binary = root.appending(path: "runtime/python/bin/python3").resolvingSymlinksInPath().path
        let executable = runtime.directory(root).appending(path: "runtime/python/bin/python3")
            .resolvingSymlinksInPath().path
        let expected = [binary, executable].sorted()
        let cwd = root.resolvingSymlinksInPath().path
        guard actual.allSatisfy({ $0.cwd == cwd }), actual.map({ $0.executable }).sorted() == expected
        else { throw conflict }
    }
    static func verifyInstallation(_ root: URL, manifestName: String = "Backend") throws {
        let managed = manifestName == "Backend" && root.standardizedFileURL.path == LocalInstallation.root.standardizedFileURL.path
        let resource = managed ? "ManagedBackend" : manifestName
        guard let manifest = Bundle.main.url(forResource: resource, withExtension: "json") else {
            throw AppFailure("Rebuild Max Plus to restore its integrity manifest.")
        }
        let names = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: manifest))
        for (name, expected) in names {
            let file = root.appending(path: name)
            guard FileManager.default.fileExists(atPath: file.path) else {
                throw AppFailure(
                    "Cannot find Max Plus. Restore its original folder in Documents, then retry.")
            }
            let actual = SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map {
                String(format: "%02x", $0)
            }.joined()
            guard actual == expected else {
                throw AppFailure(
                    "The backend changed (\(name)). Verify the installation before rebuilding this app.")
            }
        }
    }
    static func confirm() async throws {
        let html = try await Loopback.get(Loopback.web)
        let page = String(decoding: html, as: UTF8.self)
        guard page.contains("<title>Heretic Max Plus</title>") || page.contains("<title>0xTensor</title>") else {
            throw conflict
        }
        let models = try await Loopback.get(Loopback.web.appending(path: "v1/models"))
        struct Catalog: Decodable {
            struct Model: Decodable { var id: String }
            var data: [Model]
        }
        guard try JSONDecoder().decode(Catalog.self, from: models).data.first?.id == "swift-heretic-max"
        else { throw conflict }
    }
}
