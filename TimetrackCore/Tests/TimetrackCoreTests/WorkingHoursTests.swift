import Foundation
import Testing
import TimetrackCore

/// Target Hours, Days Off and the Overtime Balance (spec #5, stories 77 to 82; ticket #22).
@MainActor
struct WorkingHoursTests {
    static let monday = TrackingTests.monday // 2026-12-14 00:00 UTC
    let calendar = TrackingTests.utc
    let clock = TestClock(now: monday.addingTimeInterval(9 * 3600))
    let book: ProjectBook

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        _ = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
    }

    func at(day: Int = 0, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        Self.monday.addingTimeInterval(Double(day * 86_400 + hour * 3600 + minute * 60))
    }

    /// Tracks `text` from `start` to `end` (`nil`: keeps running).
    func track(_ text: String, from start: Date, to end: Date?) throws {
        clock.now = start
        try book.submitInputLine(text)
        guard let end else { return }
        clock.now = end
        try book.stopTracking()
    }

    func report(_ days: [Date]) -> [ReportDay] {
        book.report(days: days, calendar: calendar, roundingGridMinutes: 15, runningUntil: clock.now)
    }

    /// Runs `change` on a store on disk, then `check` on the same store opened again.
    func reopening(_ change: (ProjectBook) throws -> Void, _ check: (ProjectBook) throws -> Void) throws {
        let url = URL.temporaryDirectory.appending(path: "WorkingHoursTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do { try change(ProjectBook(url: url)) }
        try check(ProjectBook(url: url))
    }

    // MARK: Target Hours

    @Test func targetHoursDefaultToEightOnWorkdaysAndNoneOnTheWeekend() {
        #expect(Weekday.allCases.map(book.targetMinutes(for:)) == [480, 480, 480, 480, 480, 0, 0])
        #expect(report((0..<7).map { at(day: $0) }).map(\.targetMinutes) == [480, 480, 480, 480, 480, 0, 0])
    }

    @Test func changedTargetHoursApplyToTheirWeekdayAndPersist() throws {
        try reopening {
            try $0.setTargetMinutes(360, for: .friday)
            try $0.setTargetMinutes(120, for: .sunday)
        } _: { book in
            #expect(Weekday.allCases.map(book.targetMinutes(for:)) == [480, 480, 480, 480, 360, 0, 120])
            let days = book.report(days: [at(day: 4), at(day: 6)], calendar: calendar, roundingGridMinutes: 15, runningUntil: at())
            #expect(days.map(\.targetMinutes) == [360, 120])
        }
    }

    @Test func targetHoursStayWithinADay() throws {
        try book.setTargetMinutes(-15, for: .monday)
        try book.setTargetMinutes(25 * 60, for: .tuesday)
        #expect(book.targetMinutes(for: .monday) == 0)
        #expect(book.targetMinutes(for: .tuesday) == 1440)
    }

    // MARK: Days Off

    @Test func aDayOffHasNoTargetHours() throws {
        try book.addDaysOff(from: at(day: 1, 12), to: at(day: 1, 12), calendar: calendar)
        let days = report([at(day: 0), at(day: 1), at(day: 2)])
        #expect(days.map(\.isDayOff) == [false, true, false])
        #expect(days.map(\.targetMinutes) == [480, 0, 480])
    }

    @Test func everyDayOfAPeriodIsADayOffIncludingBothEnds() throws {
        // Thursday to the next Monday.
        try book.addDaysOff(from: at(day: 3, 17), to: at(day: 7, 8), calendar: calendar)
        let days = report((2...8).map { at(day: $0) })
        #expect(days.map(\.isDayOff) == [false, true, true, true, true, true, false])
        #expect(days.map(\.targetMinutes) == [480, 0, 0, 0, 0, 0, 480])
        #expect(book.daysOff(calendar: calendar).map(\.first) == [at(day: 3)])
        #expect(book.daysOff(calendar: calendar).map(\.last) == [at(day: 7)])
    }

    @Test func aPeriodEnteredBackwardsIsTheSamePeriod() throws {
        try book.addDaysOff(from: at(day: 7), to: at(day: 3), calendar: calendar)
        #expect(book.daysOff(calendar: calendar).map(\.first) == [at(day: 3)])
        #expect(book.daysOff(calendar: calendar).map(\.last) == [at(day: 7)])
    }

    @Test func periodsPersistAndAreListedByDate() throws {
        try reopening {
            try $0.addDaysOff(from: at(day: 20), to: at(day: 24), calendar: calendar)
            try $0.addDaysOff(from: at(day: 7), to: at(day: 7), calendar: calendar)
        } _: { book in
            #expect(book.daysOff(calendar: calendar).map(\.first) == [at(day: 7), at(day: 20)])
            #expect(book.daysOff(calendar: calendar).map(\.last) == [at(day: 7), at(day: 24)])
        }
    }

    @Test func aPeriodCanBeChanged() throws {
        try book.addDaysOff(from: at(day: 1), to: at(day: 2), calendar: calendar)
        let id = try #require(book.daysOff(calendar: calendar).first).id
        try book.changeDaysOff(id, from: at(day: 2), to: at(day: 3), calendar: calendar)
        #expect(book.daysOff(calendar: calendar).map(\.id) == [id])
        #expect(report((0...4).map { at(day: $0) }).map(\.isDayOff) == [false, false, true, true, false])
    }

    @Test func aPeriodIsRemovedAsAWholeAndAnOverlappingOneStays() throws {
        try book.addDaysOff(from: at(day: 0), to: at(day: 4), calendar: calendar)
        try book.addDaysOff(from: at(day: 2), to: at(day: 2), calendar: calendar)
        #expect(book.daysOff(calendar: calendar).count == 2)
        try book.removeDaysOff(#require(book.daysOff(calendar: calendar).first).id)
        #expect(report((0...4).map { at(day: $0) }).map(\.isDayOff) == [false, false, true, false, false])
    }

    @Test func theSamePeriodIsListedOnce() throws {
        try book.addDaysOff(from: at(day: 1), to: at(day: 2), calendar: calendar)
        try book.addDaysOff(from: at(day: 1, 9), to: at(day: 2, 9), calendar: calendar)
        #expect(book.daysOff(calendar: calendar).count == 1)
        try book.addDaysOff(from: at(day: 1), to: at(day: 3), calendar: calendar)
        let longer = try #require(book.daysOff(calendar: calendar).last).id
        try book.changeDaysOff(longer, from: at(day: 1), to: at(day: 2), calendar: calendar)
        #expect(book.daysOff(calendar: calendar).map(\.id) == [longer])
    }

    /// Days are calendar dates: vacation entered at home stays on its dates in another time zone.
    @Test func daysOffKeepTheirDatesInAnotherTimeZone() throws {
        try book.addDaysOff(from: at(day: 1), to: at(day: 1), calendar: calendar)
        var newYork = calendar
        newYork.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        #expect(book.daysOff(calendar: newYork).map(\.first) == [at(day: 1, 5)])
        #expect(book.isDayOff(at(day: 1, 12), calendar: newYork))
        #expect(!book.isDayOff(at(day: 1, 3), calendar: newYork))
    }

    // MARK: Overtime Balance

    /// As of the clock's time.
    func balance(grid: Int = 15) -> Int {
        book.overtimeBalanceMinutes(calendar: calendar, roundingGridMinutes: grid, asOf: clock.now)
    }

    @Test func balanceSumsTrackedMinusTargetOverAllDaysUpToToday() throws {
        try track("Fix login @Acme", from: at(day: 0, 8), to: at(day: 0, 17)) // +1:00
        // Tuesday: nothing tracked, -8:00.
        try track("Fix login @Acme", from: at(day: 2, 8), to: at(day: 2, 18, 30)) // +2:30
        #expect(balance() == -270)
    }

    @Test func todayCountsWithItsFullTargetAndTheRunningTimeEntry() throws {
        try track("Fix login @Acme", from: at(day: 0, 9), to: nil)
        clock.now = at(day: 0, 10, 30)
        #expect(balance() == -390) // 1:30 of 8:00
    }

    @Test func balanceUsesTheRoundedTimePerProjectAndDay() throws {
        // Monday: Acme 4:07 -> 4:00 in two Time Entries, No Project 4:08 -> 4:15. Exactly 8:15 of 8:00.
        try track("Fix login @Acme", from: at(8), to: at(10))
        try track("Read mail", from: at(10), to: at(14, 8))
        try track("Review @Acme", from: at(15), to: at(17, 7))
        #expect(balance(grid: 15) == 15)
        #expect(balance(grid: 1) == 15) // 8:15 exactly
        #expect(balance(grid: 60) == 0) // 4:00 and 4:00
    }

    @Test func aDayOffAndTheWeekendAddTheirTrackedTimeOnly() throws {
        try book.setOvertimeStartDate(at(day: 3), calendar: calendar)
        try book.addDaysOff(from: at(day: 3), to: at(day: 4), calendar: calendar)
        try track("Fix login @Acme", from: at(day: 4, 9), to: at(day: 4, 10))
        try track("Fix login @Acme", from: at(day: 5, 9), to: at(day: 5, 11))
        #expect(balance() == 180)
    }

    @Test func timeBeforeTheStartDateDoesNotCountEvenWithinATimeEntry() throws {
        try track("Fix login @Acme", from: at(day: 0, 8), to: at(day: 0, 20))
        try track("Deploy @Acme", from: at(day: 1, 22), to: at(day: 2, 1))
        clock.now = at(day: 2, 12)
        try book.setOvertimeStartDate(at(day: 2, 15), calendar: calendar)
        #expect(balance() == -420) // Wednesday: 1:00 of 8:00
        try book.setOvertimeStartDate(at(day: 1), calendar: calendar)
        #expect(balance() == -780) // and Tuesday: 2:00 of 8:00
    }

    @Test func aStartDateInTheFutureGivesNoBalance() throws {
        try track("Fix login @Acme", from: at(day: 0, 8), to: at(day: 0, 20))
        try book.setOvertimeStartDate(at(day: 1), calendar: calendar)
        #expect(balance() == 0)
    }

    @Test func theStartDateDefaultsToTheFirstTimeEntrysDay() throws {
        clock.now = at(day: 2, 9)
        #expect(book.overtimeStartDate(calendar: calendar) == at(day: 2))
        try track("Fix login @Acme", from: at(day: 1, 9), to: at(day: 1, 10))
        clock.now = at(day: 2, 9)
        #expect(book.overtimeStartDate(calendar: calendar) == at(day: 1))
    }

    @Test func theStartDatePersists() throws {
        try reopening {
            try $0.setOvertimeStartDate(at(day: -30, 12), calendar: calendar)
        } _: { book in
            #expect(book.overtimeStartDate(calendar: calendar) == at(day: -30))
        }
    }

    /// In Santiago the clocks go from 00:00 to 01:00 on Sunday 2026-09-06, so that Day starts at 01:00.
    @Test func reportAndBalanceAgreeWhenTheClocksSkipMidnight() throws {
        var santiago = calendar
        santiago.timeZone = try #require(TimeZone(identifier: "America/Santiago"))
        func local(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            santiago.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))!
        }
        try track("Deploy @Acme", from: local(6, 23, 30), to: local(7, 1))

        let days = book.report(days: [local(6, 12), local(7, 12)], calendar: santiago, roundingGridMinutes: 1, runningUntil: clock.now)

        #expect(days.map(\.trackedMinutes) == [30, 60])
        #expect(book.overtimeBalanceMinutes(calendar: santiago, roundingGridMinutes: 1, asOf: clock.now) == -390) // 1:30 of 8:00
    }
}
