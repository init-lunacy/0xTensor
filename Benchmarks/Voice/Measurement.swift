import Foundation
import Darwin

struct Take: Identifiable, Sendable {
    let id: Int
    var reference: String
    var samples: [Float] = []
    var duration: Double { Double(samples.count) / 16000 }
    var ready: Bool { duration >= 0.5 && !Words.tokens(reference).isEmpty }
}

enum Words {
    static func tokens(_ text: String) -> [String] {
        text.lowercased().filter { $0 != "'" && $0 != "’" }
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    static func errors(_ reference: [String], _ transcript: [String]) -> Int {
        var row = Array(0...transcript.count)
        for (i, word) in reference.enumerated() {
            var next = [i + 1]
            for (j, other) in transcript.enumerated() {
                next.append(min(row[j+1] + 1, next[j] + 1, row[j] + (word == other ? 0 : 1)))
            }
            row = next
        }
        return row.last!
    }
}

struct Reading: Sendable {
    let take: Int
    let text: String
    let milliseconds: Double
}

struct Score: Sendable, Identifiable {
    let engine: Engine
    let reads: [Reading]
    let setup: Double
    let peak: Double
    let growth: Double
    var id: String { engine.rawValue }

    func summary(_ takes: [Take]) -> String {
        let reference = Dictionary(uniqueKeysWithValues: takes.map { ($0.id, Words.tokens($0.reference)) })
        var errors = 0, count = 0
        for read in reads {
            guard let words = reference[read.take] else { continue }
            errors += Words.errors(words, Words.tokens(read.text))
            count += words.count
        }
        let sorted = reads.map(\.milliseconds).sorted()
        let mid = sorted.count / 2
        let median = (sorted[mid] + sorted[sorted.count - mid - 1]) / 2
        return String(format: "%.1f%% WER · %d edits / %d words\n%.0f ms median · %.0f ms slowest\n%.0f ms setup · %.1f MiB peak (+%.1f)",
                      100 * Double(errors) / Double(count), errors, count, median, sorted.last!, setup, peak, growth)
    }
}

/// Only this task's footprint. The operating system may host speech services separately.
final class Footprint: @unchecked Sendable {
    private static func current() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1048576 : nil
    }
    private let lock = NSLock()
    private let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "voice.footprint"))
    let baseline: Double
    private var highest: Double
    init() throws {
        guard let initial = Self.current() else { throw LabError.measurement }
        baseline = initial
        highest = initial
        timer.schedule(deadline: .now(), repeating: .milliseconds(10))
        timer.setEventHandler { [weak self] in self?.sample() }
        timer.resume()
    }
    deinit { timer.cancel() }
    private func sample() {
        if let value = Self.current() { lock.withLock { highest = max(highest, value) } }
    }
    var peak: Double {
        sample()
        return lock.withLock { highest }
    }
}
