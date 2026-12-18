import Foundation

extension RequestPlan {
    /// Search is an explicit user choice. Only the new question is sent to the provider.
    func withEvidence(_ provider: SearchProvider, _ sources: [Source]) -> Self {
        var plan = self
        plan.localEvidence = true
        plan.notes = []
        plan.recall = []
        plan.current.sources = sources
        plan.current.actions = [provider.label + " · \(sources.count) excerpts"]
        plan.suppliedText = SearchBridge.augmented(current.question, sources: sources)
        return plan
    }
}
