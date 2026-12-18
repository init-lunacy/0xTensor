import Foundation

enum SearchDepth: String, CaseIterable, Codable, Sendable {
    case quick = "Quick"
    case balanced = "Balanced"
    case deep = "Deep"
    case maximum = "Maximum"
    case custom = "Custom"
    var pilots: Int {
        switch self {
        case .quick: 4
        case .balanced: 16
        case .deep: 40
        case .maximum: 128
        case .custom: 16
        }
    }
    var patience: Int {
        switch self {
        case .quick: 4
        case .balanced: 8
        case .deep: 12
        case .maximum: 20
        case .custom: 10
        }
    }
}

struct SearchLimits: Codable, Equatable, Sendable {
    var depth: SearchDepth = .balanced
    // Applies to discovery only. A started trial and protected validation may finish.
    var minutes = 0
    var permitEdits = true
    var pivotOnPlateau = true
}

enum InterventionCost: Int, Codable, Sendable {
    case request, restart, build
}
extension StudioAxis {
    var costClass: InterventionCost {
        switch self {
        case .routing, .effort, .thinking, .allowance: .request
        case .weights, .selector: .build
        default: .restart
        }
    }
    /// Single predicate for visible counts, scheduler proposals and replay.
    func allowed(_ value: Int, effort: Int, edits: Bool) -> Bool {
        if value == 0 { return true }
        if !edits && costClass == .build { return false }
        if effort == 0 { return true }
        switch self {
        case .thinking: return false
        case .allowance: return Self.efforts[effort] != .none
        case .routing: return value != 1 && value != 2
        default: return true
        }
    }
}

extension Profile {
    /// Actual server residency. A trial may override policy per local request
    /// without changing the server defaults used by subsequent chat sessions.
    var resident: Self {
        var copy = self
        if deployment != nil {
            copy.routing = .apex
            copy.deployment?.concise = nil
            copy.deployment?.allowance = nil
        }
        return copy
    }
}

/// IDs retain their mixed-radix meaning. Inactive combinations are never submitted.
struct Domain: Sendable {
    let options: StudioOptions
    let space: ParameterSpace
    let count: Int
    let limits: SearchLimits
    init(_ o: StudioOptions) throws {
        let space = try ParameterSpace(o)
        guard let limits = o.tuning, (0...1440).contains(limits.minutes), (2...128).contains(o.budget)
        else {
            throw AppFailure("Invalid Studio 3 search budget.")
        }
        self.space = space
        self.limits = limits
        options = o
        count = space.segments.reduce(0) { total, group in
            let efforts = group.axes.contains(.effort) ? StudioAxis.effort.choices.count : 1
            return (0..<efforts).reduce(total) { partial, effort in
                var active = 1
                for (axis, size) in zip(group.axes, group.sizes) where axis != .effort {
                    active *=
                        (0..<size).filter { axis.allowed($0, effort: effort, edits: limits.permitEdits) }
                        .count
                }
                return partial + active
            }
        }
        guard count > 1 else { throw AppFailure("Enable another compatible setting or engine.") }
    }
    static func validate(_ plan: CampaignPlan) throws {
        _ = try Domain(plan.options)
        let o = plan.options
        guard o.backends.allSatisfy(plan.device.available.contains),
            Set(plan.device.available).count == plan.device.available.count,
            plan.device.available.allSatisfy({ $0.adapter.accepts(o.source) })
        else { throw AppFailure("Engine capabilities do not match this experiment.") }
    }
    func admits(_ id: Int) -> Bool {
        guard (0..<space.count).contains(id) else { return false }
        let s = space.segment(id)
        let v = s.point(id)
        let effort = s.axes.firstIndex(of: .effort).map { v[$0] } ?? 0
        for (axis, value) in zip(s.axes, v) where value != 0 {
            guard axis.allowed(value, effort: effort, edits: limits.permitEdits) else { return false }
        }
        return true
    }
    func translate(_ index: Int, from original: ParameterSpace) -> Int? {
        guard (0..<original.count).contains(index), original.source == space.source else { return nil }
        let before = original.segment(index)
        let values = before.point(index)
        guard let after = space.segments.first(where: { $0.backend == before.backend }) else {
            return nil
        }
        let id = after.index(
            after.axes.map { axis in before.axes.firstIndex(of: axis).map { values[$0] } ?? 0 })
        guard admits(id), let a = try? original.trial(index), let b = try? space.trial(id), a == b else {
            return nil
        }
        return id
    }
    func changes(_ a: Int, _ b: Int) -> [StudioAxis] {
        let x = space.features(a)
        let y = space.features(b)
        return StudioAxis.allCases.enumerated().compactMap { i, axis in
            max(0, x[i + 1]) != max(0, y[i + 1]) ? axis : nil
        }
    }
}

struct ExecutionCost: Codable, Sendable {
    let build, activation, warmup: Double
    let reused: Bool
    var valid: Bool { [build, activation, warmup].allSatisfy { $0.isFinite && $0 >= 0 } }
}

/// Only numerical measurements and closed identifiers leave the local service.
struct RequestTrace: Codable, Sendable {
    let policy: String
    let concise: Bool
    let effort: String
    var limit: Int?
    var calls = 0
    var toolSeconds = 0.0
    var engineSeconds = 0.0
    var input: Int?
    var cached: Int?
    var generated: Int?
    var reasoning: Int?
    var firstDelta: Double?
    var firstVisible: Double?
    var firstReasoning: Double?
    var longestGap: Double?
    var deltas: Int?
    var allowance: Int?
    var appliedBudgets: Int?
    var forwardedTokens: Int?
    var guided = false
    var shortcut = false
    var valid: Bool {
        Routing(rawValue: policy) != nil && Effort(rawValue: effort) != nil && (0...5).contains(calls)
            && toolSeconds.isFinite && engineSeconds.isFinite && toolSeconds >= 0 && engineSeconds >= 0
            && (firstVisible ?? .infinity) >= (firstDelta ?? 0)
            && (firstReasoning ?? .infinity) >= (firstDelta ?? 0)
            && [input, cached, generated, reasoning, limit, forwardedTokens].compactMap { $0 }.allSatisfy
            {
                (0...10_000_000).contains($0)
            }
            && [firstDelta, firstVisible, firstReasoning, longestGap].compactMap { $0 }.allSatisfy {
                $0.isFinite && $0 >= 0
            }
            && (0...5).contains(appliedBudgets ?? 0) && (0...10_000_000).contains(deltas ?? 0)
            && [50, 100, 150].contains(allowance ?? 100)
    }
}
