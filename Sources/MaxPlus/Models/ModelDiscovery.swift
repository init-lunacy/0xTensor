import Foundation
import Observation

/// Results and details are separate from the durable transfer. A stale request never replaces a new selection.
@MainActor @Observable final class ModelDiscovery {
    enum Sort: String, CaseIterable {
        case trendingScore = "Trending"
        case downloads = "Downloads"
        case likes = "Most liked"
        case lastModified = "Recently updated"
        var field: String {
            switch self {
            case .trendingScore: "trendingScore"
            case .downloads: "downloads"
            case .likes: "likes"
            case .lastModified: "lastModified"
            }
        }
    }
    var query = "Instruct-GGUF"
    var sort = Sort.downloads
    var results = [HubModel]()
    var selection: HubModel?
    var details = [String: HubDetail]()
    var problem: String?
    var detailProblem: String?
    var loading = false
    var fitting = false
    var fitsOnly = false
    var mac = MacCapacity.current
    private var request = UUID()
    private(set) var limit = 20

    func packages(_ id: String) -> [ModelPackage] {
        guard let detail = details[id] else { return [] }
        return ModelPackage.variants(detail)
    }
    func fit(_ package: ModelPackage) -> ModelFit {
        ModelFit.assess(
            package, mac: mac, coreNeeded: !LocalInstallation.hasCore && !LocalInstallation.hasFull)
    }
    var visible: [HubModel] {
        fitsOnly
            ? results.filter { model in packages(model.id).contains { fit($0).level == .recommended } }
            : results
    }

    func search(_ catalog: ModelCatalog, more: Bool = false) async {
        let token = UUID()
        request = token
        loading = true
        fitting = false
        selection = nil
        problem = nil
        detailProblem = nil
        mac = .current
        if !more {
            results = []
            details = [:]
            limit = 20
        } else {
            limit = min(100, limit + 20)
        }
        defer { if token == request { loading = false } }
        do {
            let client = try catalog.client()
            let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if HubValidation.identifier(term) {
                let detail = try await client.detail(term)
                guard request == token else { return }
                details[term] = detail
                results = [detail.model]
                selection = detail.model
            } else {
                let models = try await client.search(term, sort: sort.field, limit: limit)
                guard request == token else { return }
                var seen = Set<String>()
                results = models.filter { seen.insert($0.id).inserted }
                loading = false
                if fitsOnly { await inspectFits(catalog) } else { selection = results.first }
            }
        } catch {
            if request == token && !Task.isCancelled { problem = error.localizedDescription }
        }
    }

    func inspectFits(_ catalog: ModelCatalog) async {
        guard fitsOnly, !loading, !fitting else { return }
        let token = request
        fitting = true
        defer { if token == request { fitting = false } }
        do {
            let client = try catalog.client()
            let ids = results.map(\.id).filter { details[$0] == nil }
            for start in stride(from: 0, to: ids.count, by: 3) {
                guard fitsOnly, token == request, !Task.isCancelled else { return }
                let batch = ids[start..<min(start + 3, ids.count)]
                let rows = await withTaskGroup(of: HubDetail?.self, returning: [HubDetail].self) {
                    group in
                    for id in batch { group.addTask { try? await client.detail(id) } }
                    var page = [HubDetail]()
                    for await result in group { if let result { page.append(result) } }
                    return page
                }
                guard request == token, fitsOnly else { return }
                for detail in rows { details[detail.model.id] = detail }
                if let selected = selection, !visible.contains(selected) { selection = nil }
                if selection == nil { selection = visible.first }
            }
        } catch { problem = error.localizedDescription }
    }

    func inspect(_ catalog: ModelCatalog) async {
        detailProblem = nil
        guard let id = selection?.id, details[id] == nil else { return }
        let token = request
        do {
            let detail = try await catalog.client().detail(id)
            guard request == token, !Task.isCancelled else { return }
            details[id] = detail
        } catch {
            if request == token && selection?.id == id && !Task.isCancelled {
                detailProblem = error.localizedDescription
            }
        }
    }
}
