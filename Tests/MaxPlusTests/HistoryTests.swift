import Foundation
import Testing

@testable import MaxPlus

@Test func groupedHistoryKeepsPinsUniqueAndNewestFirst() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let now = Date(timeIntervalSince1970: 86400 * 200 + 3600)
    let pin = ThreadRecord(title: "One", updated: now, pinned: true)
    let newer = ThreadRecord(title: "Two", updated: now)
    let older = ThreadRecord(title: "Three", updated: now.addingTimeInterval(-60))
    let yesterday = ThreadRecord(title: "Four", updated: now.addingTimeInterval(-86400))
    let week = ThreadRecord(title: "Five", updated: now.addingTimeInterval(-604800))
    let earlier = ThreadRecord(title: "Six", updated: now.addingTimeInterval(-800000))
    let sections = HistorySection.sections(
        [older, yesterday, earlier, pin, newer, week],
        query: "", filter: .all, now: now, calendar: calendar)
    #expect(sections.map(\.id) == [.pinned, .today, .yesterday, .week, .older])
    #expect(sections.flatMap(\.chats).map(\.title) == ["One", "Two", "Three", "Four", "Five", "Six"])
}

@Test func filtersSearchQuestionsAndAnswersTogether() {
    let item = Turn(
        question: "Which bird?", attachments: [.init(name: "image", mime: "image/png", bytes: 5)],
        mode: .local, effort: .auto, answer: "A heron")
    let local = ThreadRecord(title: "Photos", turns: [item])
    let web = ThreadRecord(
        title: "Heron", pinned: true, turns: [.init(question: "Bird", mode: .deep, effort: .auto)])
    func rows(_ filter: HistoryFilter, _ query: String) -> [UUID] {
        HistorySection.sections([local, web], query: query, filter: filter).flatMap(\.chats).map(\.id)
    }
    #expect(rows(.files, "  HERON ") == [local.id])
    #expect(rows(.online, "bird") == [web.id])
    #expect(rows(.pinned, "photos").isEmpty)
    #expect(rows(.all, "  ").count == 2)
}
