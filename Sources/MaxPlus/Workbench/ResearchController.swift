import AppKit
import Observation
import UniformTypeIdentifiers

@MainActor @Observable final class ResearchController {
    private(set) var inbox = [ResearchProposal]()
    private(set) var shared: ResearchSnapshot?
    private(set) var checked: ResearchCheck?
    private(set) var busy = false
    private(set) var selected: ResearchProposal?
    var message: String?
    @ObservationIgnored private let shelf: ResearchShelf
    init(shelf: ResearchShelf = ResearchShelf()) { self.shelf = shelf }
    @ObservationIgnored private let helper = OptimizerHelper()
    @ObservationIgnored private var task: Task<Void, Never>?

    func refresh() {
        do {
            inbox = try shelf.list()
            shared = try shelf.shared()
            if let selected, !inbox.contains(selected) {
                self.selected = nil
                checked = nil
            }
        } catch { message = error.localizedDescription }
    }
    func copyConfiguration() {
        do {
            let config = [
                "mcpServers": [
                    "max-plus-studio": ["command": OptimizerHelper.executable.path, "args": ["mcp"]]
                        as [String: Any]
                ]
            ]
            let data = try JSONSerialization.data(
                withJSONObject: config, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(String(decoding: data, as: UTF8.self), forType: .string)
            message = "Copied local MCP configuration."
        } catch { message = error.localizedDescription }
    }
    func share(_ studio: StudioController) {
        guard let run = studio.current, run.finished, let report = studio.report else { return }
        do {
            try shelf.publish(ResearchSnapshot(run: run, report: report))
            refresh()
            message = "The latest summary is available to local clients."
        } catch { message = error.localizedDescription }
    }
    func unshare() {
        do {
            try shelf.publish(nil)
            refresh()
            message = "Sharing stopped."
        } catch { message = error.localizedDescription }
    }
    func importProposal() {
        let dialog = NSOpenPanel()
        dialog.allowedContentTypes = [.json]
        dialog.allowsMultipleSelection = false
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        do {
            let proposal = try ResearchProposal.parse(
                StudioFiles.readDocument(url, limit: ResearchProposal.capacity))
            _ = try shelf.submit(proposal)
            refresh()
            open(proposal)
        } catch { message = error.localizedDescription }
    }
    func open(_ proposal: ResearchProposal?) {
        guard !busy else { return }
        selected = proposal
        checked = nil
        message = nil
    }
    func dismiss(_ proposal: ResearchProposal) {
        do {
            try shelf.dismiss(proposal.id)
            refresh()
            message = "Removed from the inbox."
        } catch { message = error.localizedDescription }
    }
    func stop() {
        task?.cancel()
        helper.cancel()
    }

    /// The app re-runs a trusted, bundled checker. No submitted score or
    /// status file can produce a review receipt.
    func check(_ proposal: ResearchProposal) {
        guard !busy, selected == proposal else { return }
        busy = true
        checked = nil
        message = nil
        task = Task {
            defer {
                busy = false
                task = nil
            }
            do {
                try Task.checkCancellation()
                guard try shelf.load(proposal.id) == proposal else {
                    throw AppFailure("Proposal changed.")
                }
                let receipt = try await helper.check(proposal)
                guard receipt.id == proposal.id, selected == proposal else {
                    throw AppFailure("The checker returned a different proposal.")
                }
                checked = receipt
            } catch { message = Task.isCancelled ? "Check stopped." : error.localizedDescription }
        }
    }

    func stage(in studio: StudioController) -> Bool {
        guard let proposal = selected, checked?.id == proposal.id, !busy, !studio.active else {
            return false
        }
        do {
            guard try shelf.load(proposal.id) == proposal else {
                throw AppFailure("The original proposal is no longer available.")
            }
            var options = studio.options
            options.method = .portfolio
            options.protectedRun = true
            options.research = proposal
            _ = try Domain(options)
            studio.options = options
            studio.message =
                "Research proposal loaded. Review the model, limits and protected checks before starting."
            studio.showSession = false
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }
}
