import Darwin
import Foundation

enum Listener {
    static let conflict = AppFailure(
        "Another service is using the 0xTensor ports. Stop the other build and try again.")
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
        let owners = try listenerOwners(rows, uid: getuid())
        let cwd = root.resolvingSymlinksInPath().path
        for (pid, folder) in [(owners.router, root), (owners.engine, runtime.directory(root))] {
            let process = try identity(pid)
            let binary = folder.appending(path: "runtime/python/bin/python3").resolvingSymlinksInPath()
            guard process.cwd == cwd, process.executable == binary.path else { throw conflict }
        }
    }

    /// lsof groups sockets under each process. Keep the association, including for stock Metal
    /// where the router and engine intentionally run different Python executables.
    static func listenerOwners(_ rows: [String], uid: uid_t) throws -> (router: Int32, engine: Int32) {
        var current: Int32?
        var owned = false
        var ports = [String: Int32]()
        for row in rows {
            switch row.first {
            case "p":
                current = Int32(row.dropFirst())
                owned = false
            case "u": owned = row == "u\(uid)"
            case "n":
                guard owned, let current, current > 0, ports[row] == nil else { throw conflict }
                ports[row] = current
            default: continue
            }
        }
        guard ports.count == 2, let router = ports["n127.0.0.1:8863"],
            let engine = ports["n127.0.0.1:8864"], router != engine
        else { throw conflict }
        return (router, engine)
    }
    /// The shell can exit before macOS has released both TCP sockets.
    static func waitForShutdown(of old: Process?) async throws {
        for _ in 0..<100 {
            if old?.isRunning != true {
                let active = try await Task.detached { try Listener.hasListener() }.value
                if !active { return }
            }
            try await Task.sleep(for: .milliseconds(150))
        }
        throw AppFailure("The local server is still stopping. Please retry in a moment.")
    }
    static func confirm(candidate: Bool = false) async throws {
        let html = try await Loopback.get(Loopback.web)
        let page = String(decoding: html, as: UTF8.self)
        guard
            page.contains("<title>Heretic Max Plus</title>") || page.contains("<title>0xTensor</title>")
        else {
            throw conflict
        }
        let models = try await Loopback.get(Loopback.web.appending(path: "v1/models"))
        struct Catalog: Decodable {
            struct Model: Decodable { var id: String }
            var data: [Model]
            var admission: String?
        }
        let catalog = try JSONDecoder().decode(Catalog.self, from: models)
        if candidate {
            guard catalog.admission == "closed", catalog.data.isEmpty else { throw conflict }
        } else {
            guard catalog.data.first?.id == "swift-heretic-max" else { throw conflict }
        }
    }
}
