import SwiftUI
import UniformTypeIdentifiers

extension ThreadRecord {
    static func pinnedFirst(_ a: Self, _ b: Self) -> Bool {
        let lhs = a.pinOrder ?? Int.max, rhs = b.pinOrder ?? Int.max
        if lhs != rhs { return lhs < rhs }
        if a.updated != b.updated { return a.updated > b.updated }
        return a.id.uuidString < b.id.uuidString
    }

    func matchExcerpt(_ query: String) -> String? {
        guard !query.isEmpty, !title.localizedCaseInsensitiveContains(query) else { return nil }
        for turn in turns.reversed() {
            for text in [turn.question, turn.answer] {
                guard let range = text.range(of: query, options: .caseInsensitive, locale: .current) else { continue }
                let start = text.index(range.lowerBound, offsetBy: -14, limitedBy: text.startIndex) ?? text.startIndex
                return (start == text.startIndex ? "" : "…") + text[start...].prefix(96)
                    .replacingOccurrences(of: "\n", with: " ")
            }
        }
        return nil
    }
}

extension Library {
    /// Preserve conversation timestamps, archive order and every unrelated thread.
    mutating func placePin(_ id: UUID, near anchor: UUID?, after: Bool) -> Bool {
        guard id != anchor, chats.contains(where: { $0.id == id }) else { return false }
        var order = chats.filter { $0.pinned && $0.id != id }.sorted(by: ThreadRecord.pinnedFirst).map(\.id)
        if let anchor {
            guard let index = order.firstIndex(of: anchor) else { return false }
            order.insert(id, at: index + (after ? 1 : 0))
        } else {
            order.insert(id, at: 0)
        }
        let ranks = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        for index in chats.indices {
            guard let rank = ranks[chats[index].id] else { continue }
            chats[index].pinned = true
            chats[index].pinOrder = rank
        }
        return true
    }
}

extension Workspace {
    func movePin(_ id: UUID, near anchor: UUID? = nil, after: Bool = false) {
        guard ready, !locked, temporaryID != id, library.placePin(id, near: anchor, after: after) else { return }
        persist()
    }
}

struct HistoryTransfer: Codable, Transferable {
    let id: UUID
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "io.github.init-lunacy.0xtensor.chat"))
            .visibility(.ownProcess)
    }
}

struct PinTarget: ViewModifier {
    @Environment(Workspace.self) private var store
    @Environment(\.tensorTheme) private var ui
    var anchor: UUID?
    var enabled = true
    @State private var after: Bool?
    private func below(_ session: DropSession) -> Bool {
        anchor != nil && session.location.y >= session.size.height / 2
    }
    func body(content: Content) -> some View {
        content.overlay(alignment: after == true ? .bottom : .top) {
            if after != nil {
                Capsule().fill(ui.accent).frame(height: 2).allowsHitTesting(false)
            }
        }
        .dropDestination(for: HistoryTransfer.self, isEnabled: enabled) { items, session in
            defer { after = nil }
            guard items.count == 1, let item = items.first else { return }
            store.movePin(item.id, near: anchor, after: below(session))
        }
        .onDropSessionUpdated { session in
            switch session.phase {
            case .entering, .active: after = enabled ? below(session) : nil
            default: after = nil
            }
        }
    }
}

struct HistoryMatch: View {
    @Environment(\.tensorTheme) private var ui
    let text: String
    let query: String
    var body: some View {
        guard !query.isEmpty else { return Text(text).truncationMode(.middle) }
        var title = AttributedString(text)
        if let match = title.range(of: query, options: .caseInsensitive, locale: .current) {
            title[match].backgroundColor = ui.accent.opacity(0.18)
            title[match].font = .body.bold()
        }
        return Text(title).truncationMode(.tail)
    }
}
