import Foundation
import Testing
import TimetrackCore

/// Which part of the Day the Timeline opens at (ticket #72). It is Thursday, 12:00; nothing is tracked yet.
@MainActor
struct TimelineStartTests {
    let clock = TestClock(now: TrackingTests.monday.addingTimeInterval((3 * 24 + 12) * 3600))
    let book: ProjectBook
    let calendar = TrackingTests.utc

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
    }

    /// `day` counts from Monday.
    func at(_ day: Int, _ hour: Double) -> Date {
        TrackingTests.monday.addingTimeInterval((Double(day) * 24 + hour) * 3600)
    }

    func track(_ day: Int, _ start: Double, _ end: Double) throws {
        try book.createTimeEntry("Work", project: nil, start: at(day, start), end: at(day, end))
    }

    /// The first and last visible hour of the Timeline with these Days, counted from Monday.
    func visible(_ days: ClosedRange<Int>, hours: Double) -> [Double] {
        let start = book.timelineStart(days: days.map { at($0, 0) }, visibleHours: hours, now: self.clock.now, calendar: calendar)
        return [start, start + hours]
    }

    // MARK: The range

    @Test func theRegularWorkingHoursAreCentred() {
        #expect(visible(0...0, hours: 14) == [5, 19])
        #expect(visible(3...3, hours: 14) == [5, 19])
    }

    @Test func theRangeGrowsToTheTimeEntriesOfAllDaysShown() throws {
        try track(0, 6, 8)
        #expect(visible(0...0, hours: 14) == [4.5, 18.5])
        try track(1, 18, 19)
        #expect(visible(0...6, hours: 14) == [5.5, 19.5])
        #expect(visible(2...2, hours: 14) == [5, 19])
    }

    @Test func aTimeEntrySpanningMidnightCountsWithItsPartOnEachDay() throws {
        try track(0, 22, 25)
        #expect(visible(0...0, hours: 18) == [6, 24])
        #expect(visible(1...1, hours: 18) == [0, 18])
        #expect(visible(0...1, hours: 24) == [0, 24])
    }

    @Test func theCurrentTimeCountsWhenTodayIsShown() {
        clock.now = at(3, 20)
        #expect(visible(3...3, hours: 14) == [6.5, 20.5])
        #expect(visible(0...6, hours: 14) == [6.5, 20.5])
        #expect(visible(0...2, hours: 14) == [5, 19])
    }

    @Test func theRegularWorkingHoursStayVisibleWhereTheRangeJustFits() {
        clock.now = at(3, 21)
        #expect(visible(3...3, hours: 14) == [7, 21])
        clock.now = at(3, 3)
        #expect(visible(3...3, hours: 14) == [3, 17])
    }

    // MARK: Priorities, when the range does not fit

    @Test func theRegularWorkingHoursComeBeforeOtherTimeEntries() throws {
        try track(0, 0, 2)
        #expect(visible(0...0, hours: 14) == [3, 17])
        try track(1, 21, 23)
        #expect(visible(1...1, hours: 14) == [7, 21])
    }

    /// With half an hour around it, so that it is not at the very edge.
    @Test func theCurrentTimeComesBeforeTheRegularWorkingHours() throws {
        try track(3, 1, 2)
        clock.now = at(3, 22)
        #expect(visible(3...3, hours: 14) == [8.5, 22.5])
        clock.now = at(3, 3)
        #expect(visible(3...3, hours: 12) == [2.5, 14.5])
    }

    @Test func aSmallWindowShowsOnlyRegularWorkingHours() throws {
        #expect(visible(0...0, hours: 9) == [7.5, 16.5])
        try track(0, 18, 23)
        #expect(visible(0...0, hours: 9) == [8, 17])
    }

    // MARK: The Day's limits

    @Test func theTimelineDoesNotScrollBeyondTheDay() {
        clock.now = at(3, 23.9)
        #expect(visible(3...3, hours: 14) == [10, 24])
        clock.now = at(3, 0)
        #expect(visible(3...3, hours: 14) == [0, 14])
        #expect(visible(0...0, hours: 30) == [0, 30])
    }
}
