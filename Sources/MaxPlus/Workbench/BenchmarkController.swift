import AppKit
import Observation

@MainActor @Observable final class BenchmarkController {
    var finalists = 2
    var budget = 16
    var blocks = 4
    var suite = BenchmarkRequest.Suite.standard
    private(set) var active = false
    private(set) var completed = 0
    private(set) var result: BenchmarkResult?
    var issue: String?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private let helper = OptimizerHelper()
    private var request: BenchmarkRequest {
        BenchmarkRequest(suite: suite, blocks: blocks, budget: budget, finalists: finalists)
    }
    var count: Int { request.count }
    func cancel() {
        job?.cancel()
        helper.cancel()
    }
    func start() {
        guard !active else { return }
        active = true
        completed = 0
        issue = nil
        job = Task { [request] in
            defer {
                active = false
                job = nil
            }
            do {
                result = try await helper.benchmark(request) { completed = $0 }
            } catch {
                issue =
                    Task.isCancelled
                    ? "Stopped. Previous results are unchanged." : error.localizedDescription
            }
        }
    }
    func export() {
        guard let result else { return }
        let save = NSSavePanel()
        save.nameFieldStringValue = "Studio 3.5 benchmark.jsonl"
        guard save.runModal() == .OK, let file = save.url else { return }
        do { try result.raw.write(to: file, options: .atomic) } catch {
            issue = error.localizedDescription
        }
    }
}
