import Foundation

struct BenchmarkRequest {
    enum Suite: String, CaseIterable {
        case standard = "Standard"
        case stress = "Stress"
        case conflict = "Tradeoffs"
        case history = "History"
        case transfer = "Prompt shift"
        case recipes = "Weight edits"
        var families: Int { self == .standard || self == .history ? 8 : 4 }
        var partition: String {
            switch self {
            case .standard, .history: "blind"
            case .stress: "stress"
            case .conflict: "conflict"
            case .transfer: "transfer"
            case .recipes: "recipes"
            }
        }
    }
    let suite: Suite
    let blocks, budget, finalists: Int
    var count: Int { blocks * suite.families }
    var title: String {
        suite.rawValue + " · " + String(finalists) + (finalists == 1 ? " finalist" : " finalists")
    }
    var arguments: [String] {
        [
            suite.partition, "9300", String(blocks), String(budget), "0",
            BenchmarkResult.methods.joined(separator: ","), suite == .history ? "warm" : "cold",
            String(finalists),
        ]
    }
}

/// One instance per controller. Only these two operations can start a process.
/// An agent's submission is data on stdin and never supplies launch arguments.
@MainActor final class OptimizerHelper {
    static var executable: URL {
        Bundle.main.bundleURL.appending(path: "Contents/Helpers/OptimizerBench")
    }
    private var worker: Process?

    func cancel() {
        if let worker, worker.isRunning { worker.terminate() }
    }

    func check(_ proposal: ResearchProposal) async throws -> ResearchCheck {
        var data = Data()
        try await run(
            ["research", "check"], input: JSONEncoder().encode(proposal),
            failure: "Local verification failed. The proposal remains inactive."
        ) { line in
            guard data.isEmpty else { throw AppFailure("Unexpected checker output.") }
            data = line
        }
        return try JSONDecoder().decode(ResearchCheck.self, from: data)
    }

    func benchmark(_ request: BenchmarkRequest, progress: (Int) -> Void) async throws -> BenchmarkResult
    {
        var rows = [BenchmarkRecord]()
        var raw = Data()
        let decoder = JSONDecoder()
        let width = BenchmarkResult.methods.count
        try await run(request.arguments, failure: "The simulation stopped before finishing.") { line in
            guard rows.count < request.count * width else {
                throw AppFailure("Invalid benchmark output.")
            }
            rows.append(try decoder.decode(BenchmarkRecord.self, from: line))
            raw.append(line)
            raw.append(10)
            progress(rows.count / width)
        }
        return try BenchmarkResult(
            rows, raw: raw, title: request.title,
            expected: request.count, budget: request.budget)
    }

    private func run(
        _ arguments: [String], input: Data? = nil, failure: String,
        receive: (Data) throws -> Void
    ) async throws {
        try Task.checkCancellation()
        guard worker == nil else { throw AppFailure("The local checker is busy.") }
        let process = Process()
        let output = Pipe()
        let stdin = input.map { _ in Pipe() }
        process.executableURL = Self.executable
        process.arguments = arguments
        process.standardInput = stdin
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        worker = process
        defer {
            cancel()
            worker = nil
        }
        if let input, let handle = stdin?.fileHandleForWriting {
            try handle.write(contentsOf: input)
            try handle.close()
        }
        var line = Data()
        for try await byte in output.fileHandleForReading.bytes {
            if byte == 10 {
                try Task.checkCancellation()
                try receive(line)
                line.removeAll(keepingCapacity: true)
            } else {
                guard line.count < 32768 else { throw AppFailure("Oversized checker output.") }
                line.append(byte)
            }
        }
        if !line.isEmpty { try receive(line) }
        while process.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        try Task.checkCancellation()
        guard process.terminationStatus == 0 else { throw AppFailure(failure) }
    }
}
