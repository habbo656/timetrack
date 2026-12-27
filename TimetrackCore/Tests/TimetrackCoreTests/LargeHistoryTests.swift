import Foundation
import Testing
@testable import TimetrackCore // only to store thousands of Time Entries at once

/// Queries over a long history (ticket #93): those the app repeats must not get slower as the history grows, and those
/// that need all of it read plain values, which must stay equal to the store.
@MainActor
@Suite(.serialized)
struct LargeHistoryTests {
    static let calendar = {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// Friday 2026-12-18, 16:00 UTC.
    static let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 16))!
    var calendar: Calendar { Self.calendar }

    /// 12 Time Entries of 35 minutes on each of the last `workingDays` working days, of 40 Activities in 8 Projects.
    func makeBook(workingDays: Int, url: URL) throws -> ProjectBook {
        let book = try ProjectBook(url: url, clock: { Self.now })
        let projects = try (0..<8).map { try book.createProject(name: "Project\($0)", description: nil, colorHex: "#3B82F6") }
        let activities = (0..<40).map { Activity(descriptionText: "Activity \($0)", project: $0 % 9 == 8 ? nil : projects[$0 % 9]) }
        activities.forEach(book.context.insert)
        var day = calendar.startOfDay(for: Self.now), stored = 0
        while stored < workingDays {
            if !calendar.isDateInWeekend(day) {
                for index in 0..<12 {
                    let entry = TimeEntry(activity: activities[(stored * 12 + index) % 40], start: day.addingTimeInterval(Double(8 * 60 + index * 40) * 60))
                    entry.end = entry.start.addingTimeInterval(35 * 60)
                    book.context.insert(entry)
                }
                stored += 1
            }
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        try book.save()
        return book
    }

    func withStore<Result>(_ body: (URL) throws -> Result) throws -> Result {
        let folder = URL.temporaryDirectory.appending(path: "LargeHistoryTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try body(folder.appending(path: "Timetrack.store"))
    }

    /// The fastest of several runs, in milliseconds: other processes only ever add time.
    func milliseconds(_ body: () -> Void) -> Double {
        (0..<7).map { _ in
            let duration = ContinuousClock().measure(body)
            return Double(duration.components.attoseconds) / 1e15 + Double(duration.components.seconds) * 1000
        }.min()!
    }

    /// What one update of the Week view and the menu bar asks the core.
    func updateWeek(_ book: ProjectBook) {
        let week = (0..<7).map { calendar.date(byAdding: .day, value: $0 - 4, to: calendar.startOfDay(for: Self.now))! }
        #expect(book.report(days: week, calendar: calendar, roundingGridMinutes: 15, runningUntil: Self.now).projectTotals.count == 9)
        #expect(!book.gapFills(days: week, calendar: calendar).isEmpty)
        _ = book.daysOffBars(on: week, calendar: calendar)
        _ = book.overtimeStart(calendar: calendar)
        _ = book.trackedMinutes(onDayOf: Self.now, calendar: calendar, roundingGridMinutes: 15)
    }

    @Test func theWeekOfALongHistoryIsAsFastAsThatOfAShortOne() throws {
        let (short, long, balance, suggestions) = try withStore { shortURL in
            try withStore { longURL in
                let shortBook = try makeBook(workingDays: 20, url: shortURL)
                let longBook = try makeBook(workingDays: 850, url: longURL) // 10,200 Time Entries
                #expect(longBook.timeEntries.count == 10_200)
                return (milliseconds { updateWeek(shortBook) }, milliseconds { updateWeek(longBook) },
                        milliseconds { _ = longBook.overtimeBalanceMinutes(calendar: calendar, roundingGridMinutes: 15, asOf: Self.now) },
                        milliseconds { _ = longBook.suggestions(for: "Act") })
            }
        }
        print("Week: \(short) ms with 240 Time Entries, \(long) ms with 10,200; Overtime Balance \(balance) ms, suggestions \(suggestions) ms")
        // Reading all 42 times as many Time Entries would take many times as long; searching them in the store hardly any longer.
        #expect(long < short * 4 + 10)
    }

    @Test func theValuesReadAtOnceStayEqualToTheStore() throws {
        try withStore { url in
            let book = try makeBook(workingDays: 30, url: url)
            @MainActor func expectEqualToTheStore(_ step: String) throws {
                let reopened = try ProjectBook(url: url, clock: { Self.now })
                #expect(book.overtimeBalanceMinutes(calendar: calendar, roundingGridMinutes: 15, asOf: Self.now)
                    == reopened.overtimeBalanceMinutes(calendar: calendar, roundingGridMinutes: 15, asOf: Self.now), "\(step)")
                #expect(Set(book.historyIndex.entries.keys) == Set(reopened.timeEntries.map(\.id)), "\(step)")
                for entry in reopened.timeEntries {
                    let value = book.historyIndex.entries[entry.id]
                    #expect(value?.start == entry.start && value?.end == entry.end && value?.activityID == entry.activity?.id, "\(step)")
                }
                #expect(book.historyIndex.projects == Dictionary(uniqueKeysWithValues: reopened.activities.map { ($0.id, $0.project?.id) }), "\(step)")
            }
            try expectEqualToTheStore("loaded")
            let first = book.timeEntries[0], second = book.timeEntries[1], third = book.timeEntries[2]
            try book.changeTimes(of: first, start: first.start.addingTimeInterval(-3600), end: first.end)
            try expectEqualToTheStore("changed times")
            try book.split(second, at: second.start.addingTimeInterval(600))
            try expectEqualToTheStore("split")
            let undo = try #require(try book.recordingUndo { try book.delete(third) })
            try expectEqualToTheStore("deleted")
            try book.undo(undo)
            try expectEqualToTheStore("undone")
            let activity = try #require(first.activity)
            try book.update(activity, description: activity.descriptionText, project: book.projects.last)
            try expectEqualToTheStore("changed Project")
            try book.fillGaps(days: [Self.now], calendar: calendar)
            try expectEqualToTheStore("filled gaps")
            try book.start("New Activity", project: nil)
            try expectEqualToTheStore("started")
            try book.stopTracking()
            try expectEqualToTheStore("discarded")
        }
    }

    @Test func onlyChangesOfTheHistoryCountAsOne() throws {
        let book = try ProjectBook(inMemory: true, clock: { Self.now })
        book.recordHeartbeat()
        book.userInputObserved(lastInputAt: Self.now)
        try book.setGapLimitMinutes(20)
        #expect(book.historyRevision == 0)
        try book.start("Email", project: nil)
        #expect(book.historyRevision == 1)
        book.recordHeartbeat()
        #expect(book.historyRevision == 1)
    }
}
