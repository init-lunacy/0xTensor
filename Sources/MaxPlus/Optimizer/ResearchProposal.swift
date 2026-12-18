import Foundation

/// Value-only extension points. Executable authority stays in the signed app.
struct ResearchProposal: Codable, Equatable, Sendable, Identifiable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case policy, recipe, idea
        var label: String {
            switch self {
            case .policy: "Search policy"
            case .recipe: "Precision recipe"
            case .idea: "Open question"
            }
        }
    }
    let kind: Kind
    let title, hypothesis: String
    var formula: String?
    var recipe: ProjectionMix?
    var parent: String?
    var id: String { (try? StudioFiles.fingerprint(self)) ?? "" }
    static let capacity = 8192
    static func parse(_ data: Data) throws -> Self {
        guard data.count <= capacity,
            let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            Set(fields.keys).isSubset(of: ["kind", "title", "hypothesis", "formula", "recipe", "parent"]
            ),
            !fields.values.contains(where: { $0 is NSNull })
        else {
            throw AppFailure(
                "Expected a research proposal with only the advertised fields, up to 8192 bytes.")
        }
        if let value = fields["recipe"] {
            guard let object = value as? [String: Any],
                Set(object.keys) == ["family", "high", "strength"]
            else {
                throw AppFailure("A recipe contains family, high and strength.")
            }
        }
        let proposal = try JSONDecoder().decode(Self.self, from: data)
        try proposal.validate()
        return proposal
    }
    func validate() throws {
        func validText(_ s: String, limit: Int) -> Bool {
            !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && s.utf8.count <= limit
                && !s.unicodeScalars.contains {
                    CharacterSet.controlCharacters.contains($0) || $0.properties.isBidiControl
                }
        }
        guard validText(title, limit: 120), validText(hypothesis, limit: 1800),
            parent.map(StudioFiles.isDigest) ?? true
        else {
            throw AppFailure(
                "Use a short title and a single paragraph hypothesis. Parent IDs are 64 lowercase hex digits."
            )
        }
        switch kind {
        case .policy:
            guard let formula, recipe == nil else { throw AppFailure("A policy needs one formula.") }
            _ = try ResearchScore(formula)
        case .recipe:
            guard let recipe, formula == nil, recipe.valid, !StudioAxis.mixes.contains(recipe) else {
                throw AppFailure("Choose a new precision mix within the builder's supported range.")
            }
        case .idea:
            guard formula == nil && recipe == nil else { throw AppFailure("An open idea is text only.") }
        }
    }
    func check(_ o: StudioOptions) throws {
        try validate()
        guard kind != .idea, o.planner?.compares == true, o.tuning != nil, o.method == .portfolio,
            o.protectedRun, o.budget >= 2
        else {
            throw AppFailure(
                "Research requires Automatic search with protected validation. Open ideas are for review only."
            )
        }
        if kind == .recipe {
            guard o.source.edits, o.axes.contains(.weights), o.supported.contains(.weights),
                o.tuning?.permitEdits == true
            else {
                throw AppFailure(
                    "This recipe needs a compatible installed model, enabled weight builds and the projection dimension."
                )
            }
        }
    }
}

/// A short, loop-free scoring expression over measured or predicted signals.
/// No prompts, case identifiers, protected outcomes, weights or file paths.
struct ResearchScore: Sendable {
    enum Signal: String, CaseIterable, Sendable {
        case progress, uncertainty, gain, quality, risk, nearby, restart, build, cost, changes,
            switching, conflict, pressure
    }
    enum Op: String, CaseIterable, Sendable {
        case add = "+"
        case sub = "-"
        case mul = "*"
        case min, max, abs, neg, gt, select
        var arity: Int {
            switch self {
            case .abs, .neg: 1
            case .select: 3
            default: 2
            }
        }
    }
    private enum Instruction: Sendable {
        case signal(Signal)
        case number(Double)
        case operation(Op)
    }
    private let code: [Instruction]
    init(_ formula: String) throws {
        let tokens = formula.split(separator: " ")
        guard formula.utf8.count <= 512, formula.utf8.allSatisfy({ (32...126).contains($0) }),
            (1...48).contains(tokens.count)
        else { throw AppFailure("Use 1–48 space-separated tokens, up to 512 ASCII bytes.") }
        var instructions = [Instruction]()
        var depth = 0
        var reads = false
        for (index, token) in tokens.enumerated() {
            if let signal = Signal(rawValue: String(token)) {
                instructions.append(.signal(signal))
                reads = true
                depth += 1
            } else if let op = Op(rawValue: String(token)) {
                guard depth >= op.arity else {
                    throw AppFailure("Missing operand at token \(index+1) for \(op.rawValue).")
                }
                instructions.append(.operation(op))
                depth += 1 - op.arity
            } else if let x = Double(token), x.isFinite, abs(x) <= 10 {
                instructions.append(.number(x))
                depth += 1
            } else {
                throw AppFailure("Unknown signal, operator or out-of-range number at token \(index+1).")
            }
        }
        guard depth == 1, reads else {
            throw AppFailure("The expression needs a signal and one final value.")
        }
        code = instructions
    }
    func adjustment(_ signal: (Signal) -> Double) -> Double {
        var stack = [Double]()
        stack.reserveCapacity(code.count)
        for instruction in code {
            switch instruction {
            case .signal(let name): stack.append(signal(name))
            case .number(let n): stack.append(n)
            case .operation(let op):
                let b = stack.removeLast()
                let a = op.arity > 1 ? stack.removeLast() : 0
                let value: Double
                switch op {
                case .add: value = a + b
                case .sub: value = a - b
                case .mul: value = a * b
                case .max: value = max(a, b)
                case .min: value = min(a, b)
                case .abs: value = abs(b)
                case .neg: value = -b
                case .gt: value = a > b ? 1 : 0
                case .select: value = stack.removeLast() > 0 ? a : b
                }
                stack.append(min(100, max(-100, value)))
            }
        }
        return min(0.25, max(-0.25, stack[0]))
    }
}
