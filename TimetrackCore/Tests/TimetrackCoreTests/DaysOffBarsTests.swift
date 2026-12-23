import Foundation
import Testing
import TimetrackCore

/// Periods of Days Off as bars across the Report's visible Days (ticket #45).
@MainActor
struct DaysOffBarsTests {
    let calendar = TrackingTests.utc
    let book: ProjectBook

    init() throws {
        book = try ProjectBook(inMemory: true, clock: { TrackingTests.monday })
    }

    /// Day 0 is a Monday.
    func at(day: Int, _ hour: Int = 0) -> Date {
        TrackingTests.monday.addingTimeInterval(Double(day * 86_400 + hour * 3600))
    }

    func addDaysOff(_ first: Int, _ last: Int) throws {
        try book.addDaysOff(from: at(day: first), to: at(day: last), calendar: calendar)
    }

    func bars(on days: [Int?]) -> [DaysOffBar] {
        book.daysOffBars(on: days.map { $0.map { at(day: $0) } }, calendar: calendar)
    }

    @Test func aPeriodIsOneBarAcrossItsDays() throws {
        try addDaysOff(1, 3)
        let bars = bars(on: Array(0...6))
        #expect(bars.map(\.columns) == [1...3])
        #expect(bars.map(\.period) == book.daysOff(calendar: calendar))
    }

    @Test func aBarKnowsWhetherItsPeriodGoesOnBeyondTheVisibleDays() throws {
        try addDaysOff(4, 9)
        // Monday to Friday of two weeks, without the weekend.
        let first = try #require(bars(on: Array(0...4)).first)
        #expect(first.columns == 4...4)
        #expect(!first.continuesBefore)
        #expect(first.continuesAfter)
        let second = try #require(bars(on: Array(7...11)).first)
        #expect(second.columns == 0...2)
        #expect(second.continuesBefore)
        #expect(!second.continuesAfter)
    }

    @Test func aPeriodOutsideTheVisibleDaysHasNoBar() throws {
        try addDaysOff(5, 6)
        #expect(bars(on: Array(0...4)).isEmpty)
        #expect(bars(on: Array(7...11)).isEmpty)
    }

    @Test func emptyPlacesOfAMonthKeepTheirColumns() throws {
        try addDaysOff(-3, 2)
        #expect(bars(on: [nil, 1, 2, 3, nil]).map(\.columns) == [1...2])
    }

    @Test func overlappingPeriodsAreStackedAndOthersShareALane() throws {
        try addDaysOff(0, 0)
        try addDaysOff(0, 3)
        try addDaysOff(2, 5)
        try addDaysOff(4, 4)
        let bars = bars(on: Array(0...6))
        // By lane, then column: of two periods starting together, the longer one is on top.
        #expect(bars.filter { $0.lane == 0 }.map(\.columns) == [0...3, 4...4])
        #expect(bars.filter { $0.lane == 1 }.map(\.columns) == [0...0, 2...5])
        #expect(bars.count == 4)
    }
}
