import Foundation

// Search coordinates belong to research. Deployment.validate also checks
// previously saved combinations when no search engine is present.
extension BackendAdapter {
    func axes(_ source: StudioSource) -> [StudioAxis] {
        switch id {
        case .mlxLM: return [.routing]
        case .llama: return [.routing, .threads, .batch, .flash]
        case .tuned, .stock:
            var axes: [StudioAxis] = [.routing, .effort, .verification, .gpu]
            if source.asset?.nvfp4 ?? true { axes.append(.cache) }
            if source.asset?.recurrent ?? true { axes += [.state, .cached] }
            if source.asset == nil { axes.append(.selector) }
            if source.edits { axes.append(.weights) }
            return axes
        }
    }
}

enum StudioAxis: String, CaseIterable, Codable, Sendable {
    case routing = "Tool routing"
    case effort = "Reasoning"
    case cache = "KV precision"
    case state = "State precision"
    case cached = "Cached states"
    case verification = "Draft verification"
    case gpu = "GPU share"
    case selector = "Draft scale"
    case weights = "Projection recipes"
    case threads = "CPU threads"
    case batch = "Batch size"
    case flash = "Flash attention"
    case thinking = "Adaptive token budget"

    case allowance = "Reasoning allowance"
    case microbatch = "Metal microbatch"

    static let efforts: [Effort] = [.auto, .low, .high, .none, .xhigh]
    var choices: [String] {
        switch self {
        case .routing: ["Apex", "Computation", "Repair", "Greedy"]
        case .effort: ["Auto", "Low", "High", "Off", "Extra high"]
        case .cache: ["INT8", "NVFP4"]
        case .state: ["BF16", "FP32"]
        case .cached: ["Exact", "INT8"]
        case .verification: ["Auto", "All"]
        case .gpu: ["100%", "90%"]
        case .selector: ["Original", "−50%", "+50%", "−25%", "+25%"]
        case .weights: ["Original"] + Self.mixes.map(\.label)
        case .threads: ["4", "2", "6", "8"]
        case .batch: ["512", "256", "128"]
        case .flash: ["On", "Off"]
        case .allowance: ["Standard", "Half", "One and a half"]
        case .microbatch: ["Match batch", "64 tokens"]
        case .thinking: ["Standard", "Concise on short requests"]
        }
    }

    static let mixes: [ProjectionMix] = [ProjectionMix.Family.all, .attention, .expert].flatMap {
        family in
        [75, 85, 100].flatMap { strength in
            [1, 2, 3].map { split in
                ProjectionMix(high: family.size * split / 4, strength: strength, family: family)
            }
        }
    }
    func apply(
        _ index: Int, profile: inout Profile, deploy: inout Deployment, recipe: inout DiscoveryRecipe,
        effort: inout Effort, mixes: [ProjectionMix]
    ) {
        switch self {
        case .routing: profile.routing = [Routing.apex, .finite, .repair, .greedy][index]
        case .effort: effort = Self.efforts[index]
        case .cache:
            profile.compactKV = index == 1
            deploy.wideKV = index == 2 ? true : nil
        case .allowance: deploy.allowance = index == 0 ? nil : (index == 1 ? 50 : 150)
        case .microbatch: deploy.microbatch = index == 0 ? nil : 64
        case .state: deploy.fp32 = index == 1
        case .cached: deploy.compressed = index == 1
        case .verification: recipe.verifyAll = index == 1
        case .gpu: recipe.gpu = [100, 90][index]
        case .selector: recipe.selector = [0, -50, 50, -25, 25][index]
        case .weights: if index > 0 { recipe.target = mixes[index - 1] }
        case .threads: deploy.threads = [4, 2, 6, 8][index]
        case .batch: deploy.batch = [512, 256, 128][index]
        case .flash: deploy.flash = index == 0
        case .thinking: deploy.concise = index == 1 ? true : nil
        }
    }
}

enum StudioMethod: String, Codable, CaseIterable, Sendable {
    case portfolio = "Automatic"
    case grid = "Grid"
    case coordinate = "Coordinate"
    case evolutionary = "Evolution"
    case bayesian = "Bayesian"
    case pareto = "Pareto"
}
struct StudioOptions: Codable, Equatable, Sendable {
    var source: StudioSource = .installed(.focus)
    var backends: [StudioBackend] = [.tuned, .stock]
    var axes: [StudioAxis] = StudioAxis.allCases
    var method: StudioMethod = .portfolio
    var budget = 16
    var finalists = 2
    var seed: UInt64 = 42
    var useHistory = true
    var strictFloor = false
    var protectedRun = true
    var tuning: SearchLimits?
    var planner: SearchRevision?
    var extendedControls: Bool?
    var comparison: ComparisonMode?
    var research: ResearchProposal?
    var comparisons: ComparisonMode {
        planner?.compares == true && method == .portfolio ? comparison ?? .automatic : .off
    }
    var bankDesign: QuestionDesign { QuestionDesign(seed: seed, controlled: planner?.compares == true) }
    static var current: Self {
        var o = Self.adaptive
        o.planner = .controlled
        o.extendedControls = true
        return o
    }
    static var adaptive: Self {
        var o = Self()
        o.tuning = SearchLimits()
        return o
    }

    var observes: Bool { planner?.measuresItems == true }
    var expands: Bool { observes && extendedControls == true }
    func choices(_ axis: StudioAxis) -> [String] {
        if axis == .weights, let mix = research?.recipe { return axis.choices + [mix.label] }
        if expands && axis == .cache { return axis.choices + ["BF16"] }
        return axis.choices
    }
    func dimensions(_ backend: StudioBackend) -> [StudioAxis] {
        var items = backend.adapter.axes(source)
        if backend == .mlxLM { return items }
        if tuning != nil && backend != .llama { items.append(.thinking) }
        if expands { items.append(backend == .llama ? .microbatch : .allowance) }
        return items
    }

    var supported: [StudioAxis] {
        let available = Set(backends.flatMap(dimensions))
        return StudioAxis.allCases.filter { available.contains($0) }
    }
}

/// Mixed-radix indexes make every configuration addressable without materializing the grid.
struct ParameterSpace: Sendable {
    struct Segment: Sendable {
        let backend: StudioBackend
        let start: Int
        let axes: [StudioAxis]
        let sizes: [Int]
        var count: Int { sizes.reduce(1, *) }
        func point(_ id: Int) -> [Int] {
            var i = id - start
            return sizes.map { size in
                defer { i /= size }
                return i % size
            }
        }
        func index(_ point: [Int]) -> Int {
            start + zip(point, sizes).reversed().reduce(0) { $0 * $1.1 + $1.0 }
        }
    }
    let source: StudioSource
    let mixes: [ProjectionMix]
    var researchIndex: Int? {
        guard mixes.count > StudioAxis.mixes.count,
            let segment = segments.first(where: { $0.axes.contains(.weights) })
        else { return nil }
        return segment.index(segment.axes.map { $0 == .weights ? mixes.count : 0 })
    }
    let segments: [Segment]
    let count: Int

    init(_ options: StudioOptions) throws {
        let invalid = AppFailure("Choose a supported model, engine and at least one variable.")
        guard options.source.valid, !options.backends.isEmpty,
            options.backends == StudioBackend.allCases.filter({ options.backends.contains($0) }),
            Set(options.axes).count == options.axes.count, (1...128).contains(options.budget),
            (1...3).contains(options.finalists)
        else { throw invalid }
        try options.research?.check(options)
        mixes = StudioAxis.mixes + (options.research?.recipe.map { [$0] } ?? [])
        source = options.source
        var offset = 0
        var parts = [Segment]()
        for backend in options.backends {
            guard backend.adapter.accepts(options.source) else { throw invalid }
            let axes = options.dimensions(backend).filter { options.axes.contains($0) }
            let segment = Segment(
                backend: backend, start: offset, axes: axes,
                sizes: axes.map { options.choices($0).count })
            parts.append(segment)
            offset += segment.count
        }
        guard offset > 1 else { throw invalid }
        count = offset
        segments = parts
    }
    func segment(_ id: Int) -> Segment { segments.last(where: { $0.start <= id }) ?? segments[0] }
    func trial(_ id: Int) throws -> Trial {
        guard (0..<count).contains(id) else { throw AppFailure("Invalid search coordinate.") }
        let group = segment(id)
        var deploy = Deployment(source: source, backend: group.backend)
        var profile = Profile(
            weights: source.weights, runtime: group.backend == .stock ? .stock : .tuned, routing: .apex)
        var recipe = DiscoveryRecipe()
        var effort = Effort.auto
        for (axis, value) in zip(group.axes, group.point(id)) {
            axis.apply(
                value, profile: &profile, deploy: &deploy, recipe: &recipe, effort: &effort, mixes: mixes
            )
        }
        profile.deployment = deploy
        if recipe != DiscoveryRecipe() { profile.discovery = recipe }
        try deploy.validate(profile)
        return Trial(profile: profile, effort: effort)
    }
    func neighbors(_ id: Int) -> [Int] {
        let group = segment(id)
        var point = group.point(id)
        var ids = [Int]()
        for i in point.indices {
            let old = point[i]
            for value in 0..<group.sizes[i] where value != old {
                point[i] = value
                ids.append(group.index(point))
            }
            point[i] = old
        }
        for other in segments where other.backend != group.backend {
            let shared = other.axes.map { axis in group.axes.firstIndex(of: axis).map { point[$0] } ?? 0
            }
            ids.append(other.index(shared))
        }
        return ids
    }
    func features(_ id: Int) -> [Int] {
        let group = segment(id)
        let values = group.point(id)
        return [group.start]
            + StudioAxis.allCases.map { axis in group.axes.firstIndex(of: axis).map { values[$0] } ?? -1
            }
    }
}

struct StudioRandom: RandomNumberGenerator, Sendable {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9e37_79b9_7f4a_7c15
        var n = state
        n = (n ^ (n >> 30)) &* 0xbf58_476d_1ce4_e5b9
        n = (n ^ (n >> 27)) &* 0x94d0_49bb_1331_11eb
        return n ^ (n >> 31)
    }
    mutating func pick(_ n: Int) -> Int { Int(next() % UInt64(n)) }
}
