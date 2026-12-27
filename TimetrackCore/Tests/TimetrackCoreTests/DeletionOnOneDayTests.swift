import Foundation
import Testing
import TimetrackCore

/// Deleting on one Day in the Report (ticket #50): other Days keep their part of a Time Entry spanning midnight.
/// Hours count from Monday 0:00, so "23:00–25:00" ends on Tuesday at 1:00.
@MainActor
struct DeletionOnOneDayTests {
    let clock = TestClock(now: ReportTests.monday)
    let book: ProjectBook
    let calendar = TrackingTests.utc

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        clock.now = at(60)
    }

    func at(_ hour: Int, _ minute: Int = 0) -> Date {
        ReportTests.monday.addingTimeInterval(Double(hour * 3600 + minute * 60))
    }

    @discardableResult
    func track(_ description: String, _ start: Date, _ end: Date) throws -> TimeEntry {
        try book.createTimeEntry(description, project: nil, start: start, end: end)
    }

    /// A Time Entry started at `start` that still runs at `now`.
    func run(_ description: String, since start: Date, now: Date) throws -> TimeEntry {
        clock.now = start
        let entry = try book.start(description, project: nil)
        clock.now = now
        return entry
    }

    /// Every Time Entry as "9:00–10:00 Fix login".
    var history: [String] {
        func time(_ date: Date) -> String {
            let minutes = Int(date.timeIntervalSince(ReportTests.monday) / 60)
            return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
        }
        return book.timeEntries.map { "\(time($0.start))–\($0.end.map(time) ?? "") \($0.activity?.descriptionText ?? "?")" }
    }

    // MARK: Time Entries

    @Test func aTimeEntryWithinTheDayIsRemoved() throws {
        let entry = try track("Fix login", at(9), at(10))
        try track("Read mail", at(10), at(11))
        try book.delete(entry, on: at(12), calendar: calendar)
        #expect(history == ["10:00–11:00 Read mail"])
        #expect(book.activities.map(\.descriptionText) == ["Read mail"])
    }

    @Test(arguments: [(0, "24:00–25:00 Hotfix"), (24, "23:00–24:00 Hotfix")])
    func onlyTheDaysPartOfATimeEntrySpanningMidnightIsRemoved(day: Int, kept: String) throws {
        let entry = try track("Hotfix", at(23), at(25))
        try book.delete(entry, on: at(day), calendar: calendar)
        #expect(history == [kept])
    }

    @Test func theDaysBeforeAndAfterKeepTheirParts() throws {
        // Left running: too long to be entered by hand.
        let entry = try run("Migration", since: at(23), now: at(49))
        try book.stopTracking()
        try book.delete(entry, on: at(24), calendar: calendar)
        #expect(history == ["23:00–24:00 Migration", "48:00–49:00 Migration"])
        #expect(book.activities.count == 1)
    }

    @Test func aTimeEntryOfOtherDaysStays() throws {
        let entry = try track("Hotfix", at(23), at(24))
        try book.delete(entry, on: at(24), calendar: calendar)
        try book.delete(entry, on: at(-1), calendar: calendar)
        #expect(history == ["23:00–24:00 Hotfix"])
    }

    // MARK: The running Time Entry

    @Test func deletingTodaysPartOfTheRunningTimeEntryStopsTracking() throws {
        let entry = try run("Hotfix", since: at(23), now: at(25))
        try book.delete(entry, on: at(25), calendar: calendar)
        #expect(history == ["23:00–24:00 Hotfix"])
        #expect(book.runningTimeEntry == nil)
        // As after stopping by hand, the reminder waits its delay.
        #expect(!book.isNoTimerReminderDue)
        clock.now = at(25, 10)
        #expect(book.isNoTimerReminderDue)
    }

    @Test func deletingTheRunningTimeEntryOfTodayStopsTracking() throws {
        let entry = try run("Hotfix", since: at(24), now: at(25))
        try book.delete(entry, on: at(25), calendar: calendar)
        #expect(history.isEmpty)
        #expect(book.runningTimeEntry == nil)
    }

    @Test(arguments: [24, 25]) func deletingYesterdaysPartKeepsTheTimeEntryRunning(now: Int) throws {
        let entry = try run("Hotfix", since: at(23), now: at(now))
        try book.delete(entry, on: at(23), calendar: calendar)
        #expect(history == ["24:00– Hotfix"])
        #expect(book.runningTimeEntry == entry)
    }

    @Test func deletingADayInBetweenKeepsTrackingFromTheNextOne() throws {
        let entry = try run("Migration", since: at(23), now: at(50))
        try book.delete(entry, on: at(24), calendar: calendar)
        #expect(history == ["23:00–24:00 Migration", "48:00– Migration"])
        #expect(!book.isNoTimerReminderDue)
    }

    // MARK: Activities

    @Test func anActivityIsDeletedOnOneDayOnly() throws {
        try track("Fix login", at(9), at(10))
        try track("Read mail", at(10), at(11))
        try track("Fix login", at(11), at(12))
        try track("Fix login", at(23), at(25))
        try track("Fix login", at(33), at(34))
        let activity = try #require(book.activities.first { $0.descriptionText == "Fix login" })
        try book.delete(activity, on: at(12), calendar: calendar)
        #expect(history == ["10:00–11:00 Read mail", "24:00–25:00 Fix login", "33:00–34:00 Fix login"])
    }

    @Test func anActivityOfThisDayOnlyDisappears() throws {
        let activity = try #require(try track("Fix login", at(9), at(10)).activity)
        try track("Fix login", at(11), at(12))
        try book.delete(activity, on: at(12), calendar: calendar)
        #expect(history.isEmpty)
        #expect(book.activities.isEmpty)
    }

    @Test func deletingTheRunningActivityTodayStopsTracking() throws {
        try track("Hotfix", at(9), at(10))
        let entry = try run("Hotfix", since: at(23), now: at(25))
        try book.delete(try #require(entry.activity), on: at(25), calendar: calendar)
        #expect(history == ["9:00–10:00 Hotfix", "23:00–24:00 Hotfix"])
        #expect(!book.isNoTimerReminderDue)
    }

    // MARK: Undo

    /// The running "Hotfix", tracked before too, spans midnight; each deletion is taken back in one step.
    @Test(arguments: [0, 24], [false, true]) func deletingIsUndoneInOneStep(day: Int, wholeActivity: Bool) throws {
        try track("Hotfix", at(9), at(10))
        let entry = try run("Hotfix", since: at(23), now: at(25))
        let before = history, activity = try #require(entry.activity), id = entry.id
        let undo = try #require(try book.recordingUndo {
            if wholeActivity {
                try book.delete(activity, on: at(day), calendar: calendar)
            } else {
                try book.delete(entry, on: at(day), calendar: calendar)
            }
        })
        #expect(history != before)
        try book.undo(undo)
        #expect(history == before)
        #expect(book.runningTimeEntry?.id == id)
    }

    @Test func undoRejoinsATimeEntryCutInTwo() throws {
        let entry = try run("Migration", since: at(23), now: at(50))
        let undo = try #require(try book.recordingUndo { try book.delete(entry, on: at(24), calendar: calendar) })
        clock.now = at(51)
        try book.stopTracking()
        try book.undo(undo)
        #expect(history == ["23:00–51:00 Migration"])
    }
}
