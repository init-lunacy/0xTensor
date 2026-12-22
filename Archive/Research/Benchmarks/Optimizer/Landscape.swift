import Foundation

// The controller only sees each requested row. No landscape coefficients,
// family name, future outcomes or oracle query are passed to SearchRound.
enum Terrain: String, CaseIterable {
    case additive, coupled, memory, retries, costly, mirage, noisy, flat, needle, saddle, switched,
        shards, tradeoff, narrow, speedTrap, jagged, ceiling, reversal, specialist, burst, texture,
        unstructured, alternating, mixed
}
enum Partition: String {
    case develop, validation, blind, stress, expanse, expanded, conflict, transfer, recipes
}
struct Cell {
    let hits: Int
    let seconds, peak: Double
    let bias: Double
    let retries: Bool
    let error: Double
    var phase = 0
    func correct(_ id: Int, pass: Int) -> Bool {
        (id * 37 + 19 + phase * (pass + 1)) % 106 < hits
    }
    private func preserves(_ base: Self) -> Bool {
        if phase == base.phase { return true }
        for pass in 0..<2 {
            for subset in [0..<14, 14..<34] {
                let before = subset.filter { base.correct($0, pass: pass) }.count
                if subset.filter({ correct($0, pass: pass) }).count < before { return false }
            }
        }
        return true
    }
    var value: Double {
        50 * Double(hits) / 106 + 35 / (1 + seconds / 2) + 10 / (1 + seconds * 0.3) + 5 / (1 + peak / 16)
    }
    // Protected hit counts are identical across orders. Constant
    // per-question timings make the paired bootstrap bounds exact.
    func gain(over base: Self) -> Double {
        guard peak <= 22, hits >= base.hits, seconds <= base.seconds,
            hits > base.hits || seconds <= base.seconds * 0.97, preserves(base)
        else { return 0 }
        return max(0, value - base.value)
    }
}
struct Landscape {
    let kind: Terrain
    let key: UInt64
    let domain: Domain
    let table: [Int: Cell]
    let ids: [Int]
    let optimum: Double
    let cold, build: Double
    let repeatRun: Bool
    var transfer: Bool { [.ceiling, .reversal, .specialist, .burst].contains(kind) }
    static func hash(_ n: UInt64) -> UInt64 {
        var g = StudioRandom(state: n)
        return g.next()
    }
    static func unit(_ n: UInt64) -> Double { Double(hash(n) >> 11) / 9_007_199_254_740_992 }
    init(
        _ kind: Terrain, key: UInt64, priorEnabled: Bool = false, expanse: Bool = false,
        expanded: Bool = false
    ) throws {
        self.kind = kind
        self.key = key
        var o = expanded ? StudioOptions.current : StudioOptions.adaptive
        o.budget = 16
        o.finalists = 2
        o.axes = [.routing, .cache, .state, .verification, .gpu, .cached]
        if [.costly, .shards, .texture, .unstructured, .alternating, .mixed].contains(kind) {
            o.axes = [.weights, .cache, .routing]
        }
        if kind == .coupled || kind == .noisy || kind == .switched {
            o.source = .imported(
                .init(
                    id: String(repeating: "b", count: 64), family: "GGUF", gguf: true, splash: false,
                    nvfp4: false, recurrent: false))
            o.backends = [.llama]
            o.axes = o.supported
        }
        if kind == .mirage { o.axes = [.routing, .cache, .effort, .thinking, .verification] }
        if expanse || expanded { o.axes = o.supported }
        let d = try Domain(o)
        domain = d
        let legal = (0..<d.space.count).filter(d.admits)
        ids = legal
        var rng = StudioRandom(state: key)
        let target = legal[1 + rng.pick(legal.count - 1)]
        let decoy = legal[rng.pick(legal.count)]
        func vector(_ id: Int) -> [Int] {
            let s = d.space.segment(id)
            return (d.space.segments.count > 1 ? [s.start == 0 ? 0 : 1] : []) + s.point(id)
        }
        let ideal = vector(target)
        let lure = vector(decoy)
        let weights = ideal.indices.map { _ in 0.2 + Double(rng.pick(900)) / 500 }
        let order = ideal.indices.shuffled(using: &rng)
        let scale = weights.reduce(0, +)
        let pair = Array(order.prefix(2))
        let hook = rng.pick(2) + 1
        let pulse = Self.unit(key &+ 900)
        let start = 1.8 + 2.5 * pulse
        let baseQuality = 70 + rng.pick(16)
        cold = kind == .costly ? 45 : 12 + 24 * Self.unit(key &+ 700)
        build = kind == .costly ? 135 : 48
        var result = [Int: Cell]()
        for id in legal {
            let v = vector(id)
            func match(_ goal: [Int]) -> Double {
                v.indices.reduce(0.0) { $0 + (v[$1] == goal[$1] ? weights[$1] : 0) } / scale
            }
            let overlap = match(ideal)
            let trap = match(lure)
            let synergy = pair.allSatisfy { ideal[$0] == v[$0] }
            let u = Self.unit(key &+ UInt64(id) &* 8419)
            let route = try d.space.trial(id).profile.routing
            let tools = kind == .retries && route != (hook == 1 ? .finite : .repair)
            let compact = try d.space.trial(id).profile.compactKV
            let pressure = kind == .memory && !compact
            var perf = overlap
            var quality = 0.72 * overlap + 0.28 * trap
            var peak = 16.0 + 2.5 * trap
            var bias = 0.0
            var noise = 0.045
            switch kind {
            case .additive: break
            case .coupled:
                perf = 0.32 * overlap + (synergy ? 0.68 : 0)
                quality = 0.45 * perf + 0.55 * overlap
            case .memory:
                peak = pressure ? (id == 0 ? 21.7 : 21.3 + u * 2.3) : 16 + u
                perf = 0.64 * overlap + (pressure ? 0 : 0.36)
            case .retries:
                perf = 0.54 * overlap + (tools ? 0 : 0.46)
                quality = 0.5 * overlap + (tools ? 0 : 0.5)
            case .costly: perf = 0.7 * overlap + 0.3 * u
            case .mirage:
                bias = (trap - 0.5) * 0.45
                noise = 0.1
            case .noisy:
                noise = 0.26
                bias = (u - 0.5) * 0.22
            case .flat:
                result[id] = Cell(
                    hits: baseQuality, seconds: start, peak: 17, bias: 0, retries: false, error: 0)
                continue
            case .needle:
                perf = id == target ? 1 : 0.2 * u
                quality = id == target ? 1 : 0.15 * trap
            case .saddle:
                let crossed = pair.filter { ideal[$0] == v[$0] }.count == 1
                perf = 0.53 * overlap + (crossed ? 0.47 : 0)
                quality = 0.4 * overlap + 0.6 * (crossed ? 1 : 0)
            case .switched:
                perf = max(0.9 * trap, overlap)
                quality = 0.65 * perf + 0.35 * u
                noise = 0.12
            case .tradeoff:
                quality = 0.65 * (1 - overlap) + 0.35 * trap
            case .narrow:
                quality = 1 - abs(0.6 - overlap) * 1.5
                noise = 0.09
            case .speedTrap:
                quality = overlap > 0.75 ? 0.1 : overlap
                bias = overlap > 0.75 ? 0.25 : 0
            case .jagged:
                perf = 0.45 * overlap + 0.55 * u
                quality = 0.5 * trap + 0.5 * Self.unit(key &+ UInt64(id) * 32_452_843)
                noise = 0.17
            case .ceiling:
                quality = 0.68 * trap + 0.32 * overlap
                perf = 0.7 * overlap + 0.3 * u
            case .reversal:
                perf = 0.6 * overlap + 0.4 * (synergy ? 1 : 0)
                quality = 0.7 * overlap + 0.3 * u
                bias = 0.32 * (trap - overlap)
            case .specialist:
                perf = 0.75 * trap + 0.25 * u
                quality = 0.5 * overlap + 0.5 * trap
                noise = 0.22
            case .burst:
                perf = 0.45 * overlap + 0.55 * trap
                quality = 0.7 * perf + 0.3 * u
                noise = 0.32
            case .texture, .unstructured, .alternating, .mixed:
                let choice = v.last!
                let x = choice == 0 ? nil : StudioAxis.mixes[choice - 1]
                let noiseKey = Self.unit(key &+ UInt64(choice) * 9929)
                let goal = StudioAxis.mixes[Int(Self.hash(key &+ 421) % UInt64(StudioAxis.mixes.count))]
                var effect = 0.0
                if let x {
                    let ratio = Double(x.high) / Double(x.family.size)
                    let target = Double(goal.high) / Double(goal.family.size)
                    let same = x.family == goal.family
                    let near = 1 - abs(Double(x.strength - goal.strength)) / 25
                    let smooth = (same ? 0.38 : 0) + 0.30 * near + 0.32 * (1 - abs(ratio - target))
                    switch kind {
                    case .texture: effect = smooth
                    case .alternating:
                        effect =
                            (Int((ratio * 4).rounded()) + x.strength + hook).isMultiple(of: 2)
                            ? 0.2 * near : 0.7 + 0.3 * noiseKey
                    case .mixed: effect = 0.5 * smooth + 0.5 * noiseKey
                    default: effect = noiseKey
                    }
                }
                perf = 0.4 * overlap + 0.6 * effect
                quality = 0.5 * trap + 0.5 * effect
                noise = 0.11
            case .shards:
                let recipe = v.last ?? 0
                let proximity = 1 - Double(abs(recipe - (ideal.last ?? 0))) / 28
                perf = 0.45 * overlap + 0.55 * proximity
                quality = 0.75 * proximity + 0.25 * trap
            }
            let hits = min(105, baseQuality + Int((quality * 20).rounded()))
            let latency = start * (1.13 - 0.69 * perf)
            result[id] = Cell(
                hits: hits, seconds: latency, peak: peak, bias: bias, retries: tools, error: noise)
        }
        if [.ceiling, .reversal, .specialist, .burst].contains(kind) {
            for id in legal {
                // Change which questions fail without changing the hit count.
                result[id]?.phase = Int(Self.hash(key &+ UInt64(id) * 7169) % 106)
            }
        }
        table = result
        let base = result[0]!
        optimum = result.values.map { $0.gain(over: base) }.max()!
        repeatRun = priorEnabled
    }
    // Four fully enumerated settings for decision-harness regression, not search tuning.
    init(decisionFixture: Bool, peak: Double = 16) throws {
        kind = .additive
        key = 42
        var options = StudioOptions.adaptive
        options.backends = [.tuned]
        options.axes = [.cache, .state]
        domain = try Domain(options)
        ids = (0..<domain.space.count).filter(domain.admits)
        guard ids == [0, 1, 2, 3] else { throw AppFailure("Decision fixture domain changed.") }
        table = Dictionary(uniqueKeysWithValues: zip(ids, [2.0, 1.0, 1.5, 1.8]).map {
            ($0.0, Cell(hits: 106, seconds: $0.1, peak: peak, bias: 0, retries: false, error: 0))
        })
        optimum = table[1]!.gain(over: table[0]!)
        cold = 3
        build = 0
        repeatRun = false
    }
    func plan(method: StudioMethod, revision: SearchRevision?, budget: Int, minutes: Int, seed: UInt64)
        -> CampaignPlan
    {
        var o = domain.options
        o.seed = seed
        o.method = method
        o.planner = revision
        o.budget = budget
        o.tuning?.minutes = minutes
        var goals = Experiment()
        goals.corpus = .combined
        goals.repetitions = 2
        goals.minimumAccuracy = 0
        let stamp = String(repeating: "a", count: 64)
        return CampaignPlan(
            version: 3, options: o, goals: goals,
            device: .init(
                chip: "Virtual", system: "Controlled", engineHash: stamp, modelHash: stamp, cores: 10,
                gpuCores: 10, bytes: 32 << 30, lowPower: false, power: "AC", available: o.backends),
            bankHash: o.observes
                ? ((try? StudioFiles.fingerprint(o.bankDesign.pool)) ?? "") : stamp,
            suiteHash: stamp,
            finalIDs: (0..<106).map { ($0 < 14 ? "app-" : "test-") + String($0) },
            toolIDs: (14..<34).map { "test-" + String($0) })
    }
}
