import Foundation
import Testing
import TimetrackCore

/// The Timeline on the Days the clocks change (ticket #96). In Berlin 2:00 to 3:00 is skipped on 2026-03-29 and repeated
/// on 2026-10-25.
@MainActor
struct ClockHoursTests {
    static func calendar(_ timeZone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZone)!
        return calendar
    }

    static func day(_ year: Int, _ month: Int, _ day: Int, in calendar: Calendar) -> Date {
        calendar.startOfDay(for: calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!)
    }

    let berlin = calendar("Europe/Berlin")
    var spring: Date { Self.day(2026, 3, 29, in: berlin) }
    var autumn: Date { Self.day(2026, 10, 25, in: berlin) }

    /// The moment `hours` of elapsed time after `day` started.
    func after(_ hours: Double, _ day: Date) -> Date { day.addingTimeInterval(hours * 3600) }

    @Test func aNormalDayHasTheElapsedHours() {
        let day = Self.day(2026, 12, 17, in: berlin)
        for hours in stride(from: 0.0, through: 24, by: 0.25) {
            #expect(berlin.clockHours(of: after(hours, day), on: day) == hours)
            #expect(berlin.moments(atClockHours: hours, on: day) == [after(hours, day)])
        }
    }

    @Test func clockHoursAfterTheChangeMatchTheClock() {
        #expect([1.75, 2, 13.5, 23].map { berlin.clockHours(of: after($0, spring), on: spring) } == [1.75, 3, 14.5, 24])
        #expect([1.75, 2.5, 3.5, 4, 15.5, 25].map { berlin.clockHours(of: after($0, autumn), on: autumn) }
            == [1.75, 2.5, 2.5, 3, 14.5, 24])
    }

    @Test func theSkippedHourGivesTheMomentOfTheChange() {
        #expect([1.75, 2, 2.5, 3, 14.5, 24].map { berlin.moments(atClockHours: $0, on: spring) }
            == [1.75, 2, 2, 2, 13.5, 23].map { [after($0, spring)] })
    }

    @Test func theRepeatedHourGivesBothMoments() {
        #expect(berlin.moments(atClockHours: 1.75, on: autumn) == [after(1.75, autumn)])
        #expect(berlin.moments(atClockHours: 2, on: autumn) == [after(2, autumn), after(3, autumn)])
        #expect(berlin.moments(atClockHours: 2.5, on: autumn) == [after(2.5, autumn), after(3.5, autumn)])
        #expect(berlin.moments(atClockHours: 3, on: autumn) == [after(4, autumn)])
        #expect(berlin.moments(atClockHours: 24, on: autumn) == [after(25, autumn)])
        #expect(berlin.moment(atClockHours: 2.5, on: autumn, sameSideAs: after(1, autumn)) == after(2.5, autumn))
        #expect(berlin.moment(atClockHours: 2.5, on: autumn, sameSideAs: after(5, autumn)) == after(3.5, autumn))
        // Although 2:45 of the first pass is nearer.
        #expect(berlin.moment(atClockHours: 2.75, on: autumn, sameSideAs: after(3, autumn)) == after(3.75, autumn))
    }

    @Test func hoursAndMomentsOutsideTheDayCountAsItsLimits() {
        #expect(berlin.moments(atClockHours: -1, on: autumn) == [autumn])
        #expect(berlin.moments(atClockHours: 25, on: autumn) == [after(25, autumn)])
        #expect(berlin.clockHours(of: after(-1, autumn), on: autumn) == 0)
        #expect(berlin.clockHours(of: after(26, autumn), on: autumn) == 24)
    }

    @Test func aRangeWithinTheRepeatedHourIsNeverNegative() {
        func range(_ start: Double, _ end: Double) -> ClosedRange<Double> {
            berlin.clockRange(from: after(start, autumn), to: after(end, autumn), on: autumn)
        }
        #expect(range(1, 3.25) == 1...2.25)
        #expect(range(3.25, 5) == 2.25...4)
        #expect(range(2.75, 3.25) == 2.75...3)
        #expect(range(2.5, 3.5) == 2.5...3)
        #expect(range(24, 25) == 23...24)
        #expect(range(2.5, 2.5) == 2.5...2.5)
    }

    /// Every moment is found again at its clock hour, and every clock hour gives a moment of the Day.
    @Test(arguments: [
        ("Europe/Berlin", 2026, 3, 29), ("Europe/Berlin", 2026, 10, 25),
        ("America/Sao_Paulo", 2018, 11, 4), ("America/Sao_Paulo", 2018, 2, 17), // skips midnight; repeats 23:00
        ("Africa/Cairo", 2026, 4, 24), ("America/Havana", 2024, 3, 10), ("America/Havana", 2024, 11, 3), // repeats 0:00
        ("America/Nuuk", 2026, 3, 28), ("Australia/Lord_Howe", 2026, 4, 5), ("Australia/Lord_Howe", 2026, 10, 4), // half an hour
    ])
    func momentsAndClockHoursMatch(timeZone: String, year: Int, month: Int, number: Int) {
        let calendar = Self.calendar(timeZone), day = Self.day(year, month, number, in: calendar), end = calendar.nextDay(after: day)
        #expect(end.timeIntervalSince(day) != 24 * 3600)
        for moment in stride(from: day, to: end, by: 15 * 60) {
            let hours = calendar.clockHours(of: moment, on: day)
            let parts = calendar.dateComponents([.hour, .minute], from: moment)
            #expect(hours == Double(parts.hour!) + Double(parts.minute!) / 60)
            #expect(calendar.moments(atClockHours: hours, on: day).contains(moment))
        }
        #expect(calendar.clockHours(of: end, on: day) == 24)
        let moments = stride(from: 0.0, through: 24, by: 0.25).map { calendar.moments(atClockHours: $0, on: day) }
        #expect(moments.allSatisfy { !$0.isEmpty && $0.allSatisfy { day <= $0 && $0 <= end } })
        #expect(moments.map(\.first!) == moments.map(\.first!).sorted())
    }

    // MARK: The Timeline

    @Test(arguments: [(3, 29, 13.0), (10, 25, 15.0)])
    func theTimelineOpensAtTheClockHours(month: Int, number: Int, elapsedAtTwoPM: Double) throws {
        let day = Self.day(2026, month, number, in: berlin)
        let clock = TestClock(now: after(elapsedAtTwoPM + 6, day))
        let book = try ProjectBook(inMemory: true, clock: { clock.now })
        try book.createTimeEntry("Work", project: nil, start: after(elapsedAtTwoPM, day), end: after(elapsedAtTwoPM + 5, day))
        // Regular working hours from 7:00, the current time 20:00.
        #expect(book.timelineStart(days: [day], visibleHours: 14, now: clock.now, calendar: berlin) == 6.5)
    }

    @Test func aMovedTimeEntryKeepsItsElapsedTime() throws {
        for day in [spring, autumn] {
            let clock = TestClock(now: after(20, day))
            let book = try ProjectBook(inMemory: true, clock: { clock.now })
            try book.createTimeEntry("Work", project: nil, start: after(10, day), end: after(12, day))
            let entry = try #require(book.timeEntries.first)
            let interval = book.movedInterval(of: entry, toStart: berlin.moments(atClockHours: 1.5, on: day)[0], on: day,
                                              last: DateInterval(start: after(10, day), end: after(12, day)), calendar: berlin)
            #expect(interval == DateInterval(start: after(1.5, day), duration: 2 * 3600))
        }
    }
}
