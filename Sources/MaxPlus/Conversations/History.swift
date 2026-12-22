import Foundation

enum HistoryFilter: String, CaseIterable {
    case all = "All chats"
    case pinned = "Pinned"
    case files = "With files"
    case online = "Web & research"
    var symbol: String {
        switch self {
        case .all: "bubble.left.and.bubble.right"
        case .pinned: "pin"
        case .files: "paperclip"
        case .online: "globe"
        }
    }
    func includes(_ item: ThreadRecord) -> Bool {
        switch self {
        case .all: true
        case .pinned: item.pinned
        case .files: item.turns.contains { !$0.attachments.isEmpty }
        case .online: item.turns.contains { $0.mode != .local }
        }
    }
}

enum HistoryPeriod: String, CaseIterable, Identifiable {
    case pinned = "Pinned"
    case today = "Today"
    case yesterday = "Yesterday"
    case week = "Previous 7 days"
    case older = "Earlier"
    var id: Self { self }
}

/// Compute each date bucket once per query. Temporary sessions stay outside the index.
struct HistorySection: Identifiable {
    let id: HistoryPeriod
    let chats: [ThreadRecord]

    static func sections(
        _ saved: [ThreadRecord], query: String, filter: HistoryFilter,
        now: Date = Date(), calendar: Calendar = .current
    ) -> [Self] {
        let start = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: start) ?? start
        let week = calendar.date(byAdding: .day, value: -7, to: start) ?? yesterday
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var buckets: [HistoryPeriod: [ThreadRecord]] = [:]
        for chat in saved where filter.includes(chat) && chat.matches(term) {
            let period: HistoryPeriod
            if chat.pinned {
                period = .pinned
            } else if chat.updated >= start {
                period = .today
            } else if chat.updated >= yesterday {
                period = .yesterday
            } else if chat.updated >= week {
                period = .week
            } else {
                period = .older
            }
            buckets[period, default: []].append(chat)
        }
        return HistoryPeriod.allCases.compactMap { key in
            guard let items = buckets[key] else { return nil }
            return Self(id: key, chats: key == .pinned ? items.sorted(by: ThreadRecord.pinnedFirst) : items.sorted { $0.updated > $1.updated })
        }
    }
}
