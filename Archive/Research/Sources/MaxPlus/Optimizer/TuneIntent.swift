import Foundation

/// Sliders rank feasible trials. Only the explicit limits below permit a trade.
struct TunePreferences: Codable, Equatable, Sendable {
    var completion = 100, firstText = 0, quality = 0, memory = 0
    var lossPoints = 0, accuracyFloor = 0, maximumGiB = 22, slowdown = 0
    var minutes = 0
    var explore = true
    var alternateRoute: Routing?
    var minimumGain = 3

    var weights: [Int] { [completion, firstText, quality, memory] }
    var label: String {
        if weights.filter({ $0 > 0 }).count > 1 { return "Custom balance" }
        if quality > 0 { return "Accuracy" }
        if memory > 0 { return "Lower launch peak" }
        return firstText > 0 ? "First text" : "Faster replies"
    }

    func validate() throws {
        guard weights.allSatisfy({ (0...100).contains($0) }), weights.contains(where: { $0 > 0 }),
              (0...100).contains(accuracyFloor), (0...100).contains(lossPoints),
              (0...100).contains(slowdown), (12...22).contains(maximumGiB),
              (0...1440).contains(minutes), (3...30).contains(minimumGain)
        else { throw AppFailure("Check tuning limits and give at least one priority a positive weight.") }
    }
}

/// One executable workload. The revision binds the two orders, grader, warm-up,
/// cache policy and statistical thresholds, even if the question bytes stay fixed.
struct TuneIntent: Codable, Equatable, Sendable {
    let workload: String
    let calibration: String
    let baseline: Trial
    let preferences: TunePreferences
    let candidates: [Trial]
    let research: TuneResearch?
    let diagnosticOnly: Bool?

    init(baseline: Trial, preferences: TunePreferences, research: TuneResearch? = nil,
         calibration: String = TuneCalibration.revision, diagnosticOnly: Bool? = nil) throws {
        self.diagnosticOnly = diagnosticOnly
        guard [TuneCalibration.original, TuneCalibration.revision].contains(calibration) else {
            throw AppFailure("Unknown calibration. Start a fresh comparison.")
        }
        self.research = research
        if let research {
            guard StudioFiles.isDigest(research.proposal), StudioFiles.isDigest(research.question),
                  preferences.alternateRoute != nil else { throw AppFailure("Malformed tuning question.") }
        }
        try preferences.validate()
        let splash = baseline.profile.deployment == nil
        var trials = try splash
            ? SplashDomain.alternatives(for: baseline, explore: preferences.explore)
            : ProfileProof(baseline: baseline, goal: .completion, explore: preferences.explore).candidates
        if let route = preferences.alternateRoute {
            guard !splash, route != baseline.profile.routing, route != .standard else {
                throw AppFailure("Choose a different supported routing policy.")
            }
            // Isolate routing, then measure its interactions with the provider.
            trials += ([baseline] + trials).map { trial in
                var profile = trial.profile
                profile.routing = route
                return Trial(profile: profile, effort: baseline.effort)
            }
        }
        for trial in trials { try trial.profile.deployment?.validate(trial.profile) }
        guard !trials.isEmpty, Set(([baseline] + trials).map(\.id)).count == trials.count + 1 else {
            throw AppFailure("No distinct provider comparison is available.")
        }
        self.baseline = baseline
        self.preferences = preferences
        workload = splash ? "studio106.splash.fresh.v1" : "studio106.independent.warm.v1"
        self.calibration = calibration
        candidates = splash ? trials : trials.sorted { $0.id < $1.id }
    }

    var isSplash: Bool { baseline.profile.deployment == nil }
    var scope: String { isSplash ? "fresh Splash processes with measured prefix reuse" : "independent warm requests with prefix reuse disabled" }

    var options: StudioOptions {
        var value = StudioOptions.adaptive
        if let d = baseline.profile.deployment {
            value.source = d.source
            value.backends = [d.backend]
        }
        if isSplash { value.backends = [.tuned] }
        value.axes = isSplash && calibration == TuneCalibration.revision ? [.cache, .verification, .gpu] : value.supported
        value.useHistory = false
        value.strictFloor = true
        value.tuning?.permitEdits = false
        value.tuning?.minutes = preferences.minutes
        value.finalists = 1
        value.budget = candidates.count + 2
        return value
    }

    var goals: Experiment {
        Experiment(weights: [baseline.profile.weights], runtimes: [baseline.profile.runtime],
            formats: [baseline.profile.compactKV], efforts: [baseline.effort],
            corpus: .combined, repetitions: Stage.final.passes, minimumAccuracy: preferences.accuracyFloor,
            maximumGiB: preferences.maximumGiB, quality: preferences.quality,
            latency: preferences.completion, memory: preferences.memory, firstText: preferences.firstText)
    }

    var screenCount: Int { candidates.count + 2 }
    // A peak belongs to the process, not to each of its replies. Launch twice in both orders.
    var reverseLaunch: Bool { preferences.memory > 0 && calibration == TuneCalibration.revision }
    var confirmations: [Stage] {
        reverseLaunch ? [.opening, .final, .final, .closing] : [.opening, .final, .closing]
    }
    var warmups: Int { screenCount + confirmations.count }
    var replyLimit: Int { screenCount * Stage.pilot.replyCount + confirmations.count * Stage.final.replyCount }
    var trials: [Trial] { [baseline] + candidates }
    var confirmation: String {
        let routing = preferences.alternateRoute.map { " Also test " + $0.label + "." } ?? ""
        return "\(preferences.label) · Studio 106, \(scope). Up to \(replyLimit) replies and \(warmups) warm-ups. Leave chat idle. Restores your profile. No weight edits or automatic switch." + routing
    }

    func validate(_ plan: CampaignPlan) throws {
        let expected = try TuneIntent(baseline: baseline, preferences: preferences, research: research, calibration: calibration, diagnosticOnly: diagnosticOnly)
        guard self == expected, plan.options == options, plan.goals == goals,
              plan.device.available.contains(baseline.profile.deployment?.backend ?? .tuned),
              !plan.device.power.isEmpty, plan.device.power != "Unknown",
              plan.device.bytes > 0, plan.device.cores > 0,
              [plan.bankHash, plan.suiteHash, plan.device.engineHash, plan.device.modelHash].allSatisfy(StudioFiles.isDigest),
              plan.finalIDs.count == Corpus.combined.count, Set(plan.finalIDs).count == plan.finalIDs.count,
              plan.finalIDs.allSatisfy({ !$0.isEmpty }), plan.finalIDs.filter({ $0.hasPrefix("app-") }).count == 14,
              Set(plan.finalIDs).isDisjoint(with: AdaptiveScreen.ids),
              let tools = plan.toolIDs, !tools.isEmpty, Set(tools).count == tools.count,
              Set(tools).isSubset(of: Set(plan.finalIDs)) else {
            throw AppFailure("The workload, device, settings or tuning policy changed.")
        }
    }
}
