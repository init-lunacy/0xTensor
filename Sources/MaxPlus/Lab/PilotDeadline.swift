import Foundation

/// Only screening probes have a wall-clock deadline. Never convert
/// cancellations, transport errors or missing data into a measured response.
enum PilotDeadline {
    static let seconds = 30.0
    static func run<T: Sendable>(
        limit: Duration = .seconds(seconds),
        _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T? {
        try await withThrowingTaskGroup(of: T?.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(for: limit)
                return nil
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw CancellationError() }
            try Task.checkCancellation()
            return first
        }
    }
}
