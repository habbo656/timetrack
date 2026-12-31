import Foundation
import Testing
@testable import TimetrackCore // the queries are internal

/// The bounded queries that replace reading the whole history, and the start of the next Day they are often limited by.
@MainActor
struct HistoryQueryTests {
    static let monday = TrackingTests.monday // 2026-12-14 00:00 UTC
    let clock = TestClock(now: monday.addingTimeInterval(16 * 3600))
    let book: ProjectBook

    /// "A" 9:00–10:00, "B" 10:00–11:00, "C" 12:00–13:00 and "D" running since 15:00.
    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        for (name, start) in [("C", 12.0), ("A", 9), ("B", 10)] {
            try book.createTimeEntry(name, project: nil, start: at(start), end: at(start + 1))
        }
        clock.now = at(15)
        try book.submitInputLine("D")
    }

    func at(_ hour: Double) -> Date { Self.monday.addingTimeInterval(hour * 3600) }

    func names(_ entries: [TimeEntry]) -> [String] { entries.map { $0.activity?.descriptionText ?? "?" } }

    // MARK: Time Entries

    @Test(arguments: [
        (0.0, 24.0, ["A", "B", "C", "D"]),
        // Touching the period is not enough.
        (10, 12, ["B"]), (11, 12, []), (8, 9, []),
        // Partly or entirely around it.
        (9.5, 10.5, ["A", "B"]), (12.25, 12.5, ["C"]),
        // The running one is endless.
        (48, 72, ["D"]), (14, 15, []),
        // An empty period lies within one or between two.
        (12.5, 12.5, ["C"]), (10, 10, []),
    ] as [(Double, Double, [String])])
    func thoseWithTimeInThePeriodByStart(from start: Double, to end: Double, expected: [String]) {
        #expect(names(book.timeEntries(from: at(start), to: at(end))) == expected)
    }

    @Test func aLimitKeepsTheFirstInTheGivenOrder() {
        let all = #Predicate<TimeEntry> { _ in true }
        #expect(names(book.fetchTimeEntries(all, by: SortDescriptor(\.start), limit: 2)) == ["A", "B"])
        #expect(names(book.fetchTimeEntries(all, by: SortDescriptor(\.start, order: .reverse), limit: 1)) == ["D"])
        #expect(names(book.fetchTimeEntries(all, by: SortDescriptor(\.start), limit: 9)) == ["A", "B", "C", "D"])
        #expect(names(book.fetchTimeEntries(all, by: SortDescriptor(\.start))) == ["A", "B", "C", "D"])
        #expect(book.fetchTimeEntries(#Predicate { $0.start > $0.start }, by: SortDescriptor(\.start), limit: 1).isEmpty)
    }

    /// Edits are checked before they are saved.
    @Test func unsavedChangesCount() throws {
        let first = try #require(book.timeEntries.first), last = try #require(book.lastFinishedTimeEntry)
        first.end = at(9.5)
        book.context.delete(last)
        #expect(names(book.timeEntries(from: at(9.5), to: at(14))) == ["B"])
    }

    // MARK: Days

    /// The Day before the change, the Day of the change and how long that one lasts.
    @Test(arguments: [
        ("Europe/Berlin", 2026, 3, 29, 23.0), ("Europe/Berlin", 2026, 10, 25, 25), ("Europe/Berlin", 2026, 12, 31, 24),
        // Starts at 1:00.
        ("America/Sao_Paulo", 2018, 11, 4, 23),
        ("Australia/Lord_Howe", 2026, 4, 5, 24.5),
    ])
    func theNextDayStartsWhereTheClockSaysSo(timeZone: String, year: Int, month: Int, day: Int, hours: Double) throws {
        let calendar = ClockHoursTests.calendar(timeZone), start = ClockHoursTests.day(year, month, day, in: calendar)
        let next = calendar.nextDay(after: start)
        #expect(next.timeIntervalSince(start) == hours * 3600)
        #expect(next == calendar.startOfDay(for: next))
        let before = calendar.startOfDay(for: start.addingTimeInterval(-1))
        #expect(calendar.nextDay(after: before) == start)
    }
}
