import Foundation

/// Each generator owns the question and a closed-form or enumerated answer.
/// No model output, history, templates from the protected suite or external services.
enum ProbeFamily: String, CaseIterable, Codable, Sendable {
    case sequence, scheduling, records, program, paths, filtering, sets, tools

    case entailment, formatting, edits, ordering
    static var initial: [Self] { Array(allCases.prefix(8)) }

    func make(seed: UInt64, stage: Int, level: Int) -> Probe {
        let index = Self.allCases.firstIndex(of: self)!
        var rng = StudioRandom(state: seed &+ UInt64(1009 * index + stage * 101 + level * 17))
        let id = "measure2-\(seed)-\(stage)-\(rawValue)-\(level)"
        func problem(_ text: String, _ answer: String) -> Probe {
            Probe(id: id, q: text, pattern: nil, answer: answer, tool: self == .tools ? "Python" : nil)
        }
        let count = 4 + level * 3 + stage
        let k = 2 + rng.pick(5)
        switch self {
        case .sequence:
            let letters = Array("ABCDEFGHIJKLMNOP").prefix(count)
            var line = Array(letters)
            let steps = (0..<(level + 3)).map { _ in 1 + rng.pick(count - 1) }
            for i in steps {
                line = Array(line.dropFirst(i)) + Array(line.prefix(i))
                line.swapAt(0, i)
            }
            return problem(
                "Start with \(String(letters)). For each number in \(steps), rotate left by that many letters, then exchange the first letter with the letter at that zero-based index. Apply the operations in order. Return only the final string.",
                String(line))
        case .scheduling:
            let durations = (0..<count).map { _ in 1 + rng.pick(19) }
            let workers = 2 + level
            var loads = [Int](repeating: 0, count: workers)
            for d in durations {
                let i = loads.indices.min { loads[$0] < loads[$1] }!
                loads[i] += d
            }
            return problem(
                "Jobs of lengths \(durations) are assigned in list order to \(workers) identical workers. Assign each job to the worker with the least work already assigned, breaking ties by worker number. All workers start at time 0. Return only the last finish time.",
                String(loads.max()!))
        case .records:
            let n = count * 5
            var rows = [String]()
            var values = [Int]()
            let target = rng.pick(n)
            for i in 0..<n {
                let value = 1000 + rng.pick(9000)
                rows.append("R\(i+101)=\(value)")
                values.append(value)
            }
            let end = (target + k) % n
            return problem(
                "Read this register and return the values for R\(101+end) and R\(101+target), in that order, separated by a slash and nothing else.\n"
                    + rows.joined(separator: " "), "\(values[end])/\(values[target])")
        case .program:
            let values = (0..<count).map { _ in rng.pick(15) - 5 }
            var x = k
            for a in values { x = ((x * 3 + a) % 31 + 31) % 31 }
            return problem(
                "What integer does this Python program print? Return only the value.\nx = \(k)\nfor a in \(values):\n    x = (3*x + a) % 31\nprint(x)",
                String(x))
        case .paths:
            let w = 3 + level * 3 + stage
            let h = k + level
            let x = 1 + rng.pick(w - 1)
            let y = 1 + rng.pick(h - 1)
            func ways(_ a: Int, _ b: Int) -> Int {
                (1...a).reduce(1) { $0 * (b + $1) / $1 }
            }
            let result = ways(w, h) - ways(x, y) * ways(w - x, h - y)
            return problem(
                "On integer grid points walk from (0,0) to (\(w),\(h)) using only unit steps right or up. Never visit (\(x),\(y)). Return only the number of valid paths.",
                String(result))
        case .filtering:
            var values = (0..<(count + 4)).map { _ in rng.pick(31) }
            for i in 0..<3 { values[i] = i * k + 1 }
            let selected = Set(values.filter { $0 % k != 0 }).sorted(by: >)
            return problem(
                "From \(values), discard multiples of \(k), remove duplicates, and take the three largest remaining values in descending order. List as many as exist. Reply only with the numbers joined by slashes.",
                selected.prefix(3).map(String.init).joined(separator: "/"))
        case .sets:
            let n = 20 + rng.pick(20) + level * 60 + stage * 20
            let divisors = [k, k + 2, k + 3]
            let result = (1...n).filter { v in divisors.filter { v % $0 == 0 }.count == 1 }.count
            return problem(
                "Among integers 1 through \(n) inclusive, how many are divisible by exactly one of \(k), \(k+2), \(k+3)? Reply with only the count.",
                String(result))
        case .entailment:
            let labels = Array(
                [
                    "jade", "lilac", "blue", "red", "mint", "gold", "plum", "rust", "sage", "teal",
                    "silver", "rose",
                ].prefix(count))
            let gap = rng.pick(2) == 0 ? 1 + rng.pick(count - 2) : 0
            var rules = (1..<count).map { i in
                i == gap
                    ? "All \(labels[i]) objects are \(labels[i-1])."
                    : "All \(labels[i-1]) objects are \(labels[i])."
            }
            rules.shuffle(using: &rng)
            return problem(
                "These are independent category names. " + rules.joined(separator: " ")
                    + " An object belongs to jade. Is membership in \(labels[count-1]) logically guaranteed? Reply only YES or NO.",
                gap == 0 ? "YES" : "NO")
        case .formatting:
            let items = (0..<count).map { _ in 10 + rng.pick(80) }
            let keys = Array("ABCDEFGHIJKL").prefix(count).map(String.init)
            let table = zip(keys, items).map { "\($0)=\($1)" }.joined(separator: ", ")
            let i = rng.pick(count)
            let j = (i + 1 + rng.pick(count - 1)) % count
            let result = "{\"left\":\(items[j]),\"right\":\(items[i])}"
            return problem(
                "From \(table), put the value for \(keys[j]) under left and the value for \(keys[i]) under right. Return only compact JSON with those keys in that order, numbers unquoted and no spaces.",
                result)
        case .edits:
            let words = [
                "wind", "road", "star", "rain", "lake", "tree", "moon", "sand", "snow", "hill", "rock",
                "wave",
            ]
            let original = Array(words.prefix(count))
            let text = original.shuffled(using: &rng)
            let indexes = (0..<(level + 2)).map { _ in rng.pick(count) }
            var result = text
            for i in indexes { result.insert(result.remove(at: i), at: 0) }
            return problem(
                "Edit the line '\(text.joined(separator:" "))'. For positions \(indexes.map{$0+1}), in order, move the word currently at that one-based position to the front. Reply only with the final words separated by single spaces.",
                result.joined(separator: " "))
        case .ordering:
            let names = Array(
                ["Ada", "Bo", "Cy", "Di", "Eve", "Flo", "Gus", "Hal", "Ivy", "Jo", "Kai", "Lea"].prefix(
                    count)
            ).shuffled(using: &rng)
            var facts = (1..<count).map { i in "The arrival of \(names[i]) was after \(names[i-1])." }
            facts.shuffle(using: &rng)
            let i = 1 + rng.pick(count - 2)
            return problem(
                "All arrivals were distinct. " + facts.joined(separator: " ")
                    + " Who arrived immediately before \(names[i])? Reply only with the name.",
                names[i - 1])
        case .tools:
            let n = 90 + rng.pick(80) + level * 200
            let result = (1...n).reduce(0) { $0 + (($1 * $1 + k * $1 + stage) % 17) }
            return problem(
                "Use Python to sum the individual remainders of (i*i + \(k)*i + \(stage)) modulo 17 for i from 1 to \(n) inclusive. Return only the sum.",
                String(result))
        }
    }
}
