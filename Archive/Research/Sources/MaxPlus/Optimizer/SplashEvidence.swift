import Foundation

/// The standard Max Plus router stays fixed. No selector edits, route overrides or model builds.
enum SplashDomain {
    static func alternatives(for baseline: Trial, explore: Bool) throws -> [Trial] {
        guard baseline.profile == Profile() else {
            throw AppFailure("Select the original Max Plus profile for this comparison.")
        }
        // One change at a time, then interactions. The baseline retains its original identity.
        func trial(allRows: Bool = false, compact: Bool = false, gpu: Int = 100) -> Trial {
            var profile = Profile(compactKV: compact)
            if allRows || gpu != 100 { profile.discovery = DiscoveryRecipe(verifyAll: allRows, gpu: gpu) }
            return Trial(profile: profile, effort: baseline.effort)
        }
        let first = trial(allRows: true)
        guard explore else { return [first] }
        return [first, trial(compact: true), trial(gpu: 90), trial(allRows: true, compact: true),
                trial(allRows: true, gpu: 90), trial(compact: true, gpu: 90),
                trial(allRows: true, compact: true, gpu: 90)]
    }
}

extension SplashSettings {
    func sameModel(as other: Self?) -> Bool {
        guard let other else { return false }
        return build == other.build && target == other.target && layout == other.layout
    }

    func matches(_ profile: Profile, proof: Bool) -> Bool {
        let recipe = profile.discovery ?? DiscoveryRecipe()
        return profile.runtime == .tuned && profile.weights == .focus && profile.routing == .standard
            && profile.deployment == nil && recipe.valid && !recipe.needsBuild
            && !instance.isEmpty && StudioFiles.isDigest(target) && StudioFiles.isDigest(layout)
            && !build.isEmpty && format == (profile.compactKV ? "nvfp4" : "int8")
            && verification == (recipe.verifyAll ? "all" : "auto") && gpu == recipe.gpu
            && persistent != proof && diskLimit == (proof || profile != Profile() ? 1 : 6) << 30
    }
}

/// Cumulative native clocks are optional. A reset or a partial pair leaves the
/// diagnostic unavailable. Selection and certification never depend on these clocks.
struct SplashTiming: Codable, Sendable {
    let prefill, decode: Double

    var valid: Bool { prefill.isFinite && decode.isFinite && prefill >= 0 && decode >= 0 }

    static func total(_ samples: [TrialSample]) -> Self? {
        guard !samples.isEmpty else { return nil }
        var prefill = 0.0, decode = 0.0
        for sample in samples {
            guard let timing = sample.splash?.timing, timing.valid else { return nil }
            prefill += timing.prefill
            decode += timing.decode
        }
        let value = Self(prefill: prefill, decode: decode)
        return value.valid ? value : nil
    }
}

/// A single router reply may include several sequential model calls for tools.
struct SplashSample: Codable, Sendable {
    let instance: String
    let start, calls, prompt, reused, decoded, drafted, accepted, batches: Int
    var timing: SplashTiming?
    var acceptance: Double? { drafted > 0 ? Double(accepted) / Double(drafted) : nil }
    var valid: Bool {
        timing?.valid != false && start >= 0 && start < Int.max - 5 && (1...5).contains(calls)
            && prompt > 0 && reused >= 0 && reused <= prompt && decoded > 0
            && batches > 0 && batches <= decoded && accepted >= 0 && accepted <= drafted && accepted <= decoded
    }

    static func validate(_ row: StudioRow, after prior: [StudioRow]) throws {
        let invalid = AppFailure("Missing, mixed or inconsistent Splash measurements.")
        guard let settings = row.provider?.splash, prior.allSatisfy({
            guard let last = $0.provider?.splash else { return false }
            return last.instance != settings.instance && settings.sameModel(as: last)
        }) else { throw invalid }
        var end: Int?
        for sample in row.result.samples {
            guard let delta = sample.splash, delta.valid, delta.instance == settings.instance,
                  sample.draftAcceptance == delta.acceptance, end.map({ delta.start == $0 }) ?? (1...5).contains(delta.start) else { throw invalid }
            end = delta.start + delta.calls
        }
    }
}
