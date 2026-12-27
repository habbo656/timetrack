import Foundation
import Testing
import TimetrackCore

/// Drag & drop in the Timeline (ticket #2). The history on Monday: "Early" 8:00–8:05, "Fix login" 9:00–10:00, "Read mail"
/// 10:20–10:50, "Review" 11:07–11:37, "Deploy" running since 13:00; it is 14:10.
@MainActor
struct TimeEntryDraggingTests {
    let clock = TestClock(now: ReportTests.monday)
    let book: ProjectBook
    let calendar = TrackingTests.utc

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        clock.now = at(14, 10)
        for (start, end, text) in [(at(8), at(8, 5), "Early"), (at(9), at(10), "Fix login"), (at(10, 20), at(10, 50), "Read mail"),
                                   (at(11, 7), at(11, 37), "Review")] {
            try book.createTimeEntry(text, project: nil, start: start, end: end)
        }
        clock.now = at(13)
        try book.submitInputLine("Deploy")
        clock.now = at(14, 10)
    }

    /// On Monday; earlier Days have negative hours.
    func at(_ hour: Int, _ minute: Int = 0) -> Date {
        ReportTests.monday.addingTimeInterval(Double(hour * 3600 + minute * 60))
    }

    func entry(_ description: String) throws -> TimeEntry {
        try #require(book.timeEntries.first { $0.activity?.descriptionText == description })
    }

    // MARK: Edges

    @Test func aDraggedEdgeSnapsToTheQuarterHour() throws {
        let login = try entry("Fix login")
        #expect(book.draggedTime(of: .start, of: login, to: at(8, 40)) == at(8, 45))
        #expect(book.draggedTime(of: .end, of: login, to: at(9, 36)) == at(9, 30))
    }

    @Test func aDraggedEdgeSnapsToTheNeighbourAndStopsThere() throws {
        let mail = try entry("Read mail")
        #expect(book.draggedTime(of: .start, of: mail, to: at(9, 10)) == at(10))
        #expect(book.draggedTime(of: .end, of: mail, to: at(11, 5)) == at(11, 7))
        #expect(book.draggedTime(of: .end, of: mail, to: at(12)) == at(11, 7))
    }

    @Test func anEndSnapsToTheCurrentTimeAndStopsThere() throws {
        try book.delete(try entry("Deploy"))
        let review = try entry("Review")
        #expect(book.draggedTime(of: .end, of: review, to: at(14, 8)) == at(14, 10))
        #expect(book.draggedTime(of: .end, of: review, to: at(16)) == at(14, 10))
    }

    @Test func aTimeEntryKeepsFifteenMinutes() throws {
        let login = try entry("Fix login"), review = try entry("Review")
        #expect(book.draggedTime(of: .start, of: login, to: at(11)) == at(9, 45))
        #expect(book.draggedTime(of: .end, of: login, to: at(8)) == at(9, 15))
        // 11:22 would leave 15 minutes but is no time to snap to.
        #expect(book.draggedTime(of: .start, of: review, to: at(12)) == at(11, 15))
        #expect(book.draggedTime(of: .end, of: review, to: at(10)) == at(11, 30))
    }

    @Test func aShorterTimeEntryGetsNoShorterButLonger() throws {
        let early = try entry("Early")
        #expect(book.draggedTime(of: .end, of: early, to: at(7)) == at(8, 5))
        #expect(book.draggedTime(of: .start, of: early, to: at(8, 30)) == at(8))
        #expect(book.draggedTime(of: .end, of: early, to: at(8, 14)) == at(8, 15))
    }

    @Test func anEdgeCanBeDraggedBackToWhereItWas() throws {
        #expect(book.draggedTime(of: .start, of: try entry("Review"), to: at(11, 8)) == at(11, 7))
        #expect(book.draggedTime(of: .end, of: try entry("Read mail"), to: at(10, 51)) == at(10, 50))
    }

    @Test func theStartOfTheRunningTimeEntryCanBeDragged() throws {
        let deploy = try entry("Deploy")
        #expect(book.draggedTime(of: .start, of: deploy, to: at(11)) == at(11, 37))
        #expect(book.draggedTime(of: .start, of: deploy, to: at(14, 9)) == at(13, 45))
    }

    // MARK: Moving

    /// Moves a Time Entry's start to the given times one after the other, as the pointer does.
    func move(_ description: String, to starts: Date..., on day: Date = ReportTests.monday) throws -> DateInterval {
        let entry = try entry(description)
        let original = DateInterval(start: entry.start, end: try #require(entry.end))
        return starts.reduce(original) { book.movedInterval(of: entry, toStart: $1, on: day, last: $0, calendar: calendar) }
    }

    @Test func aMovedTimeEntryKeepsItsDurationAndSnapsToTheQuarterHour() throws {
        #expect(try move("Review", to: at(12, 2)) == DateInterval(start: at(12), end: at(12, 30)))
    }

    @Test func aMovedTimeEntrySnapsToItsNeighboursOnBothSides() throws {
        #expect(try move("Read mail", to: at(10, 38)) == DateInterval(start: at(10, 37), end: at(11, 7)))
        #expect(try move("Review", to: at(10, 52)) == DateInterval(start: at(10, 50), end: at(11, 20)))
    }

    @Test func aMovedTimeEntryStopsAtItsNeighbour() throws {
        // Half over "Fix login" at most: beyond, it stays where it was last.
        #expect(try move("Read mail", to: at(9, 50)) == DateInterval(start: at(10), end: at(10, 30)))
        #expect(try move("Read mail", to: at(9, 50), at(9, 30)) == DateInterval(start: at(10), end: at(10, 30)))
    }

    @Test func aMovedTimeEntryJumpsIntoFreeSpaceItFitsInto() throws {
        // Over "Fix login" to the free 55 minutes before it.
        #expect(try move("Read mail", to: at(9, 30), at(8, 16)) == DateInterval(start: at(8, 15), end: at(8, 45)))
        // An hour does not fit there, nor between "Read mail" and "Review".
        #expect(try move("Fix login", to: at(10, 30)) == DateInterval(start: at(9), end: at(10)))
        #expect(try move("Fix login", to: at(12)) == DateInterval(start: at(12), end: at(13)))
    }

    @Test func aMovedTimeEntryStaysOutOfTheFuture() throws {
        try book.delete(try entry("Deploy"))
        #expect(try move("Read mail", to: at(13, 50)) == DateInterval(start: at(13, 40), end: at(14, 10)))
        #expect(try move("Read mail", to: at(13, 50), at(18)) == DateInterval(start: at(13, 40), end: at(14, 10)))
    }

    @Test func aTimeEntryCanBeMovedToAnotherDayButNotAcrossMidnight() throws {
        let sunday = at(-24)
        #expect(try move("Fix login", to: at(-10), on: sunday) == DateInterval(start: at(-10), end: at(-9)))
        #expect(try move("Fix login", to: at(0, -20), on: sunday) == DateInterval(start: at(-1), end: at(0)))
        #expect(try move("Fix login", to: at(0, -40)) == DateInterval(start: at(0), end: at(1)))
    }

    @Test func theRunningTimeEntryAndOneSpanningMidnightCannotBeMoved() throws {
        let night = try book.createTimeEntry("Night shift", project: nil, start: at(-1), end: at(1))
        let evening = try book.createTimeEntry("Evening", project: nil, start: at(-25), end: at(-24))
        #expect(!book.canMove(try entry("Deploy"), calendar: calendar))
        #expect(!book.canMove(night, calendar: calendar))
        // Ends at midnight, but does not span it.
        #expect(book.canMove(evening, calendar: calendar))
        #expect(book.canMove(try entry("Fix login"), calendar: calendar))
    }

    // MARK: Dragging over empty space

    func newInterval(from anchor: Date, to moment: Date) -> DateInterval? {
        book.newInterval(from: anchor, to: moment, calendar: calendar)
    }

    @Test func aNewTimeEntryGetsTheDraggedRangeInBothDirections() {
        #expect(newInterval(from: at(6, 2), to: at(7, 20)) == DateInterval(start: at(6), end: at(7, 15)))
        #expect(newInterval(from: at(7, 20), to: at(6, 2)) == DateInterval(start: at(6), end: at(7, 15)))
    }

    @Test func aNewTimeEntryIsLimitedByItsNeighboursAndTheCurrentTime() throws {
        #expect(newInterval(from: at(12), to: at(9)) == DateInterval(start: at(11, 37), end: at(12)))
        #expect(newInterval(from: at(12), to: at(15)) == DateInterval(start: at(12), end: at(13)))
        try book.delete(try entry("Deploy"))
        #expect(newInterval(from: at(12), to: at(15)) == DateInterval(start: at(12), end: at(14, 10)))
    }

    @Test func aNewTimeEntryHasAtLeastFifteenMinutesWhereThereIsRoom() {
        #expect(newInterval(from: at(6), to: at(6, 3)) == DateInterval(start: at(6), end: at(6, 15)))
        #expect(newInterval(from: at(6), to: at(5, 58)) == DateInterval(start: at(5, 45), end: at(6)))
        // Next to a neighbour it grows the other way.
        #expect(newInterval(from: at(12, 55), to: at(12, 59)) == DateInterval(start: at(12, 45), end: at(13)))
        #expect(newInterval(from: at(11, 40), to: at(11, 38)) == DateInterval(start: at(11, 37), end: at(11, 52)))
    }

    @Test func aNewTimeEntryFillsAShorterGap() throws {
        try book.createTimeEntry("Call", project: nil, start: at(11, 45), end: at(12))
        #expect(newInterval(from: at(11, 40), to: at(11, 42)) == DateInterval(start: at(11, 37), end: at(11, 45)))
    }

    @Test func aNewTimeEntryStaysOnItsDay() {
        #expect(newInterval(from: at(-1), to: at(3)) == DateInterval(start: at(-1), end: at(0)))
        #expect(newInterval(from: at(0, -3), to: at(0, -1)) == DateInterval(start: at(0, -15), end: at(0)))
    }

    @Test func noNewTimeEntryWhereTimeIsTrackedOrInTheFuture() {
        #expect(newInterval(from: at(9, 30), to: at(12)) == nil)
        #expect(newInterval(from: at(15), to: at(12)) == nil)
    }

    // MARK: Plausible dates (ticket #101)

    @Test func anEdgeStopsAt24Hours() throws {
        let night = try book.createTimeEntry("Night shift", project: nil, start: at(-30), end: at(-20))
        #expect(book.draggedTime(of: .start, of: night, to: at(-50)) == at(-44))
        #expect(book.draggedTime(of: .end, of: night, to: at(5)) == at(-6))
        // One that is longer already gets only shorter.
        clock.now = at(-120)
        try book.submitInputLine("Forgotten")
        clock.now = at(-80)
        try book.stopTracking()
        clock.now = at(14, 10)
        let long = try entry("Forgotten")
        #expect(book.draggedTime(of: .start, of: long, to: at(-125)) == at(-120))
        #expect(book.draggedTime(of: .end, of: long, to: at(-75)) == at(-80))
        #expect(book.draggedTime(of: .end, of: long, to: at(-90)) == at(-90))
    }

    @Test func nothingIsDraggedBeforeTheEarliestSelectableDay() throws {
        let earliest = calendar.earliestSelectableDay, hour: TimeInterval = 3600
        let first = try book.createTimeEntry("First", project: nil, start: earliest.addingTimeInterval(hour),
                                             end: earliest.addingTimeInterval(2 * hour), calendar: calendar)
        #expect(book.draggedTime(of: .start, of: first, to: earliest.addingTimeInterval(-hour), calendar: calendar) == earliest)
        let place = DateInterval(start: first.start, duration: hour), dayBefore = earliest.addingTimeInterval(-12 * hour)
        #expect(book.movedInterval(of: first, toStart: dayBefore, on: dayBefore, last: place, calendar: calendar) == place)
        #expect(newInterval(from: dayBefore, to: dayBefore.addingTimeInterval(hour)) == nil)
    }

    /// In Berlin, 25 October 2026 has 25 hours.
    @Test func aNewTimeEntryLastsAtMost24HoursOnTheDayTheClocksGoBack() throws {
        var berlin = Calendar(identifier: .gregorian)
        berlin.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        let day = try #require(berlin.date(from: DateComponents(year: 2026, month: 10, day: 25))), end = berlin.nextDay(after: day)
        #expect(end.timeIntervalSince(day) == 25 * 3600)
        let down = try #require(book.newInterval(from: day, to: end, calendar: berlin))
        #expect(down == DateInterval(start: day, duration: 24 * 3600))
        let up = try #require(book.newInterval(from: end.addingTimeInterval(-60), to: day, calendar: berlin))
        #expect(up == DateInterval(start: end.addingTimeInterval(-24 * 3600), end: end))
        try book.createTimeEntry("Long day", project: nil, start: down.start, end: down.end, calendar: berlin)
    }

    // MARK: Storing

    @Test func droppingChangesOnlyTheTimes() throws {
        let login = try entry("Fix login"), deploy = try entry("Deploy")
        try book.changeTimes(of: login, start: at(12), end: at(13))
        #expect(login.start == at(12) && login.end == at(13))
        #expect(login.activity?.descriptionText == "Fix login")
        try book.changeTimes(of: login, start: at(9), end: at(10))
        try book.changeTimes(of: deploy, start: at(12, 30), end: nil)
        #expect(deploy.start == at(12, 30) && deploy.end == nil)
        #expect(throws: TimeEntryEditError.endOfRunning) { try book.changeTimes(of: deploy, start: at(12), end: at(13)) }
        #expect(throws: TimeEntryEditError.self) { try book.changeTimes(of: login, start: at(9), end: at(10, 21)) }
        #expect(login.end == at(10))
    }
}
