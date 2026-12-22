import Foundation

/// Accounting is separate from admission: a pending reservation is not spent
/// until its outcome is known. This keeps journalling from changing next().
struct TuneLedger: Codable, Sendable {
    struct Pending: Codable, Sendable {
        let job: JobSpec
        let reservedSeconds: Double
        let started: Date
    }
    struct Charge: Codable, Sendable {
        let afterRows: Int
        let seconds: Double
        let reason: String
    }
    var carriedSeconds: Double = 0
    var preflightSeconds: Double?
    var cleanupSeconds: Double?
    var restored: Bool?
    var parent: UUID?
    var exactPlan: String?
    var pending: Pending?
    var charges: [Charge] = []
}

extension Campaign {
    var allInSeconds: Double { spentSeconds + (ledger?.cleanupSeconds ?? 0) }

    var spentSeconds: Double {
        let startingCost = (ledger?.carriedSeconds ?? 0) + (ledger?.preflightSeconds ?? 0)
        return startingCost + rows.reduce(0) { $0 + $1.setupSeconds + $1.result.total }
            + (ledger?.charges.filter { $0.afterRows <= rows.count }.reduce(0) { $0 + $1.seconds } ?? 0)
    }

    func validateLedger() throws {
        guard let ledger else { return }
        let invalid = AppFailure("Invalid tuning cost or recovery journal.")
        let exact = try StudioFiles.fingerprint(plan)
        guard [ledger.preflightSeconds, ledger.cleanupSeconds].compactMap({ $0 }).allSatisfy({ $0.isFinite && $0 >= 0 }),
            (ledger.cleanupSeconds == nil) == (ledger.restored == nil),
            plan.version == 5, ledger.carriedSeconds.isFinite, ledger.carriedSeconds >= 0,
            ledger.exactPlan == nil || ledger.exactPlan == exact,
            ledger.charges.allSatisfy({ $0.afterRows >= 0 && $0.afterRows <= rows.count
                && $0.seconds.isFinite && $0.seconds >= 0 && !$0.reason.isEmpty }),
            spentSeconds.isFinite else { throw invalid }
        if let pending = ledger.pending {
            guard !finished, pending.reservedSeconds.isFinite, pending.reservedSeconds > 0,
                pending.started.timeIntervalSince1970.isFinite, try next() == pending.job else { throw invalid }
        }
    }
}
