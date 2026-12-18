import Darwin
import Foundation

struct ResearchTransport {
    typealias Object = ResearchTool.Object
    let shelf: ResearchShelf
    private var initialized = false
    private var ready = false
    private let limit = 65536
    init(shelf: ResearchShelf = ResearchShelf()) { self.shelf = shelf }

    static func cli(_ args: [String]) throws {
        guard args.count <= 1, let command = ResearchTool(rawValue: args.first ?? "guide") else {
            throw AppFailure("Try research guide, context, explore, check, submit or inbox.")
        }
        var input = Object()
        if [.check, .submit, .explore].contains(command) {
            let bytes = try FileHandle.standardInput.readDocument(limit: 65536)
            guard let fields = try JSONSerialization.jsonObject(with: bytes) as? Object else {
                throw AppFailure("Expected a JSON object on standard input.")
            }
            input = fields
        }
        let result = try command.call(input, shelf: ResearchShelf())
        FileHandle.standardOutput.write(try ResearchTool.data(result) + Data([10]))
    }

    mutating func serve() throws {
        var line = Data()
        var discard = false
        var buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            let n = Darwin.read(STDIN_FILENO, &buffer, buffer.count)
            if n < 0 && errno == EINTR { continue }
            guard n > 0 else { return }
            for byte in buffer.prefix(n) {
                if byte == 10 {
                    let response =
                        discard ? failure(NSNull(), -32600, "Request exceeds 64 KiB.") : respond(line)
                    if let response {
                        FileHandle.standardOutput.write(try ResearchTool.data(response) + Data([10]))
                    }
                    line.removeAll(keepingCapacity: true)
                    discard = false
                } else if line.count < limit {
                    line.append(byte)
                } else {
                    discard = true
                }
            }
        }
    }
    private func failure(_ id: Any, _ code: Int, _ message: String) -> Object {
        ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message] as Object]
    }
    private mutating func respond(_ bytes: Data) -> Object? {
        guard let json = try? JSONSerialization.jsonObject(with: bytes) else {
            return failure(NSNull(), -32700, "Malformed JSON.")
        }
        guard let message = json as? Object, message["jsonrpc"] as? String == "2.0",
            let name = message["method"] as? String
        else {
            return failure(NSNull(), -32600, "Invalid JSON-RPC request.")
        }
        guard let id = message["id"] else {
            if name == "notifications/initialized" && initialized { ready = true }
            return nil
        }
        guard id is String || (id is Int && CFGetTypeID(id as CFTypeRef) != CFBooleanGetTypeID()) else {
            return failure(NSNull(), -32600, "Expected a string or integer request ID.")
        }
        let params = message["params"] as? Object ?? [:]
        func ok(_ result: Object) -> Object { ["jsonrpc": "2.0", "id": id, "result": result] }
        if name == "ping" { return ok([:]) }
        if name == "initialize" {
            guard !initialized, let version = params["protocolVersion"] as? String else {
                return failure(id, -32602, "Expected a protocol version.")
            }
            initialized = true
            let supported = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
            return ok([
                "protocolVersion": supported.contains(version) ? version : supported[0],
                "capabilities": ["tools": Object()],
                "serverInfo": ["name": "max-plus-research", "version": "3.5"],
            ])
        }
        guard ready else { return failure(id, -32002, "Initialize Studio first.") }
        if name == "tools/list" { return ok(["tools": ResearchTool.allCases.map(\.metadata)]) }
        guard name == "tools/call" else { return failure(id, -32601, "Method unavailable.") }
        guard let key = params["name"] as? String,
            let tool = ResearchTool.allCases.first(where: { "studio_" + $0.rawValue == key }),
            params["arguments"] == nil || params["arguments"] is Object
        else {
            return failure(id, -32602, "Unknown tool or invalid arguments.")
        }
        do {
            let result = try tool.call(params["arguments"] as? Object ?? [:], shelf: shelf)
            let text = String(decoding: try ResearchTool.data(result), as: UTF8.self)
            return ok(["content": [["type": "text", "text": text]], "isError": false])
        } catch {
            let reason =
                (error as? AppFailure)?.message
                ?? "Invalid input or unavailable local store. See studio_guide."
            return ok(["content": [["type": "text", "text": reason]], "isError": true])
        }
    }
}
