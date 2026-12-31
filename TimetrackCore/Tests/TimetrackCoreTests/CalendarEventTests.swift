import Foundation
import Testing
@testable import TimetrackCore // only to make saving fail

/// Events of the user's calendar in the store (ticket #3). Tracked on Monday: "Checkout API" @Acme 10:00–12:00 and
/// running since 14:00; it is 15:00.
@MainActor
struct CalendarEventTests {
    struct DiskFull: Error {}
    let clock = TestClock(now: ReportTests.monday)
    let book: ProjectBook
    let acme: Project

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        for (time, text) in [(at(10), "Checkout API @Acme"), (at(12), "stop"), (at(14), "Checkout API @Acme")] {
            clock.now = time
            try book.submitInputLine(text)
        }
        clock.now = at(15)
    }

    func at(_ hour: Int, _ minute: Int = 0) -> Date { ReportTests.monday.addingTimeInterval(Double(hour * 3600 + minute * 60)) }

    func event(_ id: String, _ start: Date, _ end: Date, series: String? = nil) -> CalendarEvent {
        CalendarEvent(id: id, title: "Event \(id)", start: start, end: end, seriesID: series)
    }

    func store(_ events: CalendarEvent...) throws { try book.storeCalendarEvents(events, from: at(0), to: at(72)) }

    var shown: [String] { book.calendarEvents(from: at(0), to: at(72)).map(\.id) }

    var history: [String] {
        func time(_ date: Date) -> String {
            let minutes = Int(date.timeIntervalSince(ReportTests.monday) / 60)
            return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
        }
        return book.timeEntries.map { "\(time($0.start))–\($0.end.map(time) ?? "") \($0.activity.map(book.inputText) ?? "?")" }
    }

    // MARK: Storing

    @Test func onlyEventsThatTakeTimeAreShown() throws {
        var allDay = event("all-day", at(0), at(24)), cancelled = event("cancelled", at(9), at(10)), declined = event("declined", at(9), at(10))
        allDay.isAllDay = true
        cancelled.isCancelled = true
        declined.isDeclined = true
        try store(event("b", at(11), at(12)), event("a", at(9), at(10)), event("empty", at(9), at(9)), allDay, cancelled, declined)
        #expect(shown == ["a", "b"])
    }

    @Test func aRefreshReplacesTheEventsOfItsPeriodOnly() throws {
        try store(event("moved", at(9), at(10)), event("gone", at(9), at(10)), event("tomorrow", at(33), at(34)))
        #expect(try book.storeCalendarEvents([event("moved", at(11), at(12))], from: at(0), to: at(24)))
        #expect(book.calendarEvents(from: at(0), to: at(72)) == [event("moved", at(11), at(12)), event("tomorrow", at(33), at(34))])
        // Nothing new.
        #expect(try !book.storeCalendarEvents([event("moved", at(11), at(12))], from: at(0), to: at(24)))
    }

    @Test func anEventMovedIntoThePeriodIsStoredOnce() throws {
        try store(event("a", at(33), at(34)))
        try book.storeCalendarEvents([event("a", at(9), at(10))], from: at(0), to: at(24))
        #expect(book.calendarEvents(from: at(0), to: at(72)) == [event("a", at(9), at(10))])
    }

    @Test func anEventIsNoTrackedTime() throws {
        let before = history, revision = book.historyRevision
        try store(event("a", at(9), at(10)))
        #expect(history == before)
        #expect(book.historyRevision == revision)
    }

    // MARK: Taking over and hiding

    @Test func takingOverWinsOverTrackedTimeAndIsNotOfferedAgain() throws {
        let before = history, event = event("a", at(11), at(13))
        try store(event)
        #expect(book.takeOverChanges(event).map(\.activityDescription) == ["Checkout API"])
        let undo = try #require(try book.recordingUndo { try book.takeOver(event, project: acme) })
        #expect(history == ["10:00–11:00 Checkout API @Acme", "11:00–13:00 Event a @Acme", "14:00– Checkout API @Acme"])
        #expect(shown.isEmpty)
        // Nor after a refresh.
        try store(event)
        #expect(shown.isEmpty)
        try book.undo(undo)
        #expect(history == before)
        #expect(shown == ["a"])
    }

    @Test func anOngoingEventIsBookedUntilItsEnd() throws {
        let event = event("a", at(14, 30), at(16))
        try store(event)
        try book.takeOver(event, project: nil)
        #expect(history.suffix(2) == ["14:00–14:30 Checkout API @Acme", "14:30– Event a"])
        #expect(book.bookedUntil == at(16))
    }

    @Test func aFutureOrOverlongEventIsNotTakenOver() throws {
        let future = event("a", at(16), at(17)), conference = event("b", at(-30), at(1))
        #expect(!book.canTakeOver(future))
        #expect(!book.canTakeOver(conference))
        #expect(throws: TimeEntryEditError.inFuture) { try book.takeOver(future, project: nil) }
        #expect(throws: TimeEntryEditError.tooLong) { try book.takeOver(conference, project: nil) }
    }

    @Test func aSingleEventOfASeriesIsHidden() throws {
        let first = event("a", at(9), at(10), series: "s"), second = event("b", at(33), at(34), series: "s")
        try store(first, second)
        let undo = try #require(try book.recordingUndo { try book.hide(first) })
        #expect(shown == ["b"])
        try store(first, second)
        #expect(shown == ["b"])
        try book.undo(undo)
        #expect(shown == ["a", "b"])
    }

    @Test func aFailedSaveKeepsTheEvent() throws {
        let before = history, event = event("a", at(12), at(13))
        try store(event)
        book.simulatedSaveFailure = DiskFull()
        #expect(throws: DiskFull.self) { try book.takeOver(event, project: nil) }
        #expect(throws: DiskFull.self) { try book.hide(event) }
        book.simulatedSaveFailure = nil
        #expect(shown == ["a"])
        #expect(history == before)
    }

    // MARK: The Project of a series

    @Test func theProjectChosenLastTimeForASeriesIsPreselected() throws {
        let website = try book.createProject(name: "Website", description: nil, colorHex: "#F59E0B")
        let days = (0..<4).map { event("\($0)", at(9 - 24 * $0), at(10 - 24 * $0), series: "s") }
        #expect(book.preselectedProject(for: days[0]) == nil)
        try book.takeOver(days[3], project: acme)
        #expect(book.preselectedProject(for: days[0]) == acme)
        clock.now = at(15, 1)
        try book.takeOver(days[2], project: website)
        // Hiding chooses no Project.
        clock.now = at(15, 2)
        try book.hide(days[1])
        #expect(book.preselectedProject(for: days[0]) == website)
        #expect(book.preselectedProject(for: event("x", at(9), at(10), series: "other")) == nil)
        #expect(book.preselectedProject(for: event("x", at(9), at(10))) == nil)
        // It could not be typed in the Input Line.
        try book.archive(website)
        #expect(book.preselectedProject(for: days[0]) == nil)
    }

    @Test func deletingAProjectLeavesItsEventsTakenOverWithoutAProject() throws {
        let website = try book.createProject(name: "Website", description: nil, colorHex: "#F59E0B")
        let taken = event("taken", at(8), at(9), series: "s"), other = event("other", at(12), at(13), series: "t")
        try store(taken, other)
        try book.takeOver(taken, project: website)
        try book.takeOver(other, project: acme)
        try book.delete(try #require(book.timeEntries.first))
        try book.delete(website)
        let decisions = Dictionary(uniqueKeysWithValues: book.storedCalendarDecisions.map { ($0.eventID, $0.projectID) })
        #expect(decisions == ["taken": nil, "other": acme.id])
        #expect(shown.isEmpty)
    }

    // MARK: Meetings

    @Test func theEventsAtTheTimeOfAMeetingAreOffered() throws {
        try store(event("before", at(9), at(10)), event("meeting", at(10), at(10, 30)), event("next", at(10, 30), at(11)),
                  event("focus", at(8), at(12)))
        // Joined 2 minutes early, left 3 minutes late.
        #expect(book.calendarEvents(during: DateInterval(start: at(9, 58), end: at(10, 33))).map(\.id) == ["meeting", "focus"])
        #expect(book.calendarEvents(during: DateInterval(start: at(12, 30), end: at(13))).isEmpty)
    }

    @Test func namingAMeetingAfterAnEventTakesItOver() throws {
        let event = event("a", at(10), at(12), series: "s")
        try store(event)
        let meeting = try #require(book.timeEntries.first)
        let undo = try #require(try book.recordingUndo { try book.nameMeeting(meeting, "Event a", project: acme, event: event) })
        #expect(history.first == "10:00–12:00 Event a @Acme")
        #expect(shown.isEmpty)
        #expect(book.preselectedProject(for: self.event("b", at(33), at(34), series: "s")) == acme)
        try book.undo(undo)
        #expect(shown == ["a"])
        // Something else than the event.
        try book.nameMeeting(try #require(book.timeEntries.first), "Phone call", project: nil, event: nil)
        #expect(shown == ["a"])
    }
}
