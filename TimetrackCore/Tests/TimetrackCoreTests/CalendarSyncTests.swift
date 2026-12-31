import Foundation
import Testing
@testable import TimetrackCore // only to make saving fail

/// Answers with the `events` of the calendar "work" and those `otherEvents` names, or fails with `error`.
@MainActor
final class FakeCalendar: CalendarProvider {
    var events: [CalendarEvent] = []
    var otherEvents: [EventCalendar.ID: [CalendarEvent]] = [:]
    var allCalendars = [EventCalendar(id: "work", title: "Calendar", account: "Exchange", isPreselected: true)]
    var accessError: CalendarError?
    var error: CalendarError?
    /// Only reading the events fails.
    var eventsError: CalendarError?
    private(set) var periods: [DateInterval] = []

    func requestAccess() async throws(CalendarError) {
        if let accessError { throw accessError }
        error = nil
    }

    func calendars() throws(CalendarError) -> [EventCalendar] {
        if let error { throw error }
        return allCalendars
    }

    func events(in period: DateInterval, of calendarIDs: Set<EventCalendar.ID>) throws(CalendarError) -> [CalendarEvent] {
        if let eventsError { throw eventsError }
        periods.append(period)
        let chosen = (calendarIDs.contains("work") ? events : []) + otherEvents.filter { calendarIDs.contains($0.key) }.flatMap(\.value)
        return chosen.filter { $0.start < period.end && $0.end > period.start }
    }
}

/// Keeping the stored events up to date (ticket #3). It is Monday, 9:00.
@MainActor
struct CalendarSyncTests {
    struct DiskFull: Error {}
    static let now = ReportTests.monday.addingTimeInterval(9 * 3600)
    let book: ProjectBook
    let provider = FakeCalendar()
    let sync: CalendarSync

    init() throws {
        book = try ProjectBook(inMemory: true, clock: { Self.now })
        sync = CalendarSync(book: book, provider: provider)
        provider.events = [event("today", 0)]
    }

    func event(_ id: String, _ day: Double) -> CalendarEvent {
        let start = Self.now.addingTimeInterval(day * 86400)
        return CalendarEvent(id: id, title: id, start: start, end: start.addingTimeInterval(3600), seriesID: nil)
    }

    var stored: [String] { book.calendarEvents(from: .distantPast, to: .distantFuture).map(\.id) }

    @Test func connectingReadsTheEvents() async {
        sync.refresh()
        #expect(provider.periods.isEmpty)
        #expect(!sync.isConnected)
        await sync.connect()
        #expect(sync.isConnected)
        #expect(!sync.isConnecting)
        #expect(stored == ["today"])
        #expect(sync.problem == nil)
        // Also after a restart.
        #expect(CalendarSync(book: book, provider: provider).isConnected)
    }

    @Test(arguments: [CalendarError.denied, .noCalendar]) func withoutAccessNothingIsConnected(error: CalendarError) async {
        provider.accessError = error
        await sync.connect()
        #expect(!sync.isConnected)
        #expect(!sync.isConnecting)
        #expect(sync.problem == error)
        #expect(provider.periods.isEmpty)
        provider.accessError = nil
        await sync.connect()
        #expect(sync.isConnected)
        #expect(sync.problem == nil)
    }

    @Test func disconnectingRemovesTheEvents() async throws {
        await sync.connect()
        try sync.disconnect()
        #expect(!sync.isConnected)
        #expect(stored.isEmpty)
        #expect(!CalendarSync(book: book, provider: provider).isConnected)
    }

    @Test func aFailedSaveLeavesTheConnectionAsItWas() async throws {
        book.simulatedSaveFailure = DiskFull()
        await sync.connect()
        #expect(!sync.isConnected)
        #expect(sync.problem == .notStored)
        book.simulatedSaveFailure = nil
        await sync.connect()
        book.simulatedSaveFailure = DiskFull()
        #expect(throws: DiskFull.self) { try sync.disconnect() }
        #expect(sync.isConnected)
        #expect(stored == ["today"])
    }

    /// After an update, macOS may have to ask again; the user may withdraw the access or remove the account.
    @Test(arguments: [CalendarError.notAllowedYet, .denied, .noCalendar])
    func whenReadingFailsTheLastKnownEventsStay(error: CalendarError) async {
        await sync.connect()
        provider.error = error
        sync.refresh()
        #expect(sync.isConnected)
        #expect(sync.problem == error)
        #expect(stored == ["today"])
        // Refused again: still the same.
        provider.accessError = .denied
        await sync.connect()
        #expect(sync.isConnected)
        #expect(sync.problem == .denied)
        #expect(stored == ["today"])
        provider.accessError = nil
        provider.events.append(event("tomorrow", 1))
        await sync.connect()
        #expect(sync.problem == nil)
        #expect(stored == ["today", "tomorrow"])
    }

    /// Besides "work", a calendar of the user's own with one event.
    private func addPrivateCalendar() {
        provider.allCalendars.append(EventCalendar(id: "home", title: "Home", account: "iCloud", isPreselected: false))
        provider.otherEvents["home"] = [event("dentist", 2)]
    }

    @Test func theCalendarForWorkIsShownUntilTheUserChooses() async throws {
        addPrivateCalendar()
        await sync.connect()
        #expect(sync.calendars.map(\.id) == ["work", "home"])
        #expect(sync.shownCalendarIDs == ["work"])
        #expect(stored == ["today"])
        try sync.setShown("home", true)
        #expect(stored == ["today", "dentist"])
        try sync.setShown("work", false)
        #expect(stored == ["dentist"])
        // Also after a restart.
        let restarted = CalendarSync(book: book, provider: provider)
        restarted.refresh()
        #expect(restarted.shownCalendarIDs == ["home"])
        #expect(stored == ["dentist"])
        // None is a choice as well.
        try sync.setShown("home", false)
        #expect(stored.isEmpty)
        sync.refresh()
        #expect(sync.shownCalendarIDs.isEmpty)
        #expect(stored.isEmpty)
    }

    @Test func withoutACalendarForWorkAllAreShown() async {
        addPrivateCalendar()
        provider.allCalendars.removeFirst()
        await sync.connect()
        #expect(sync.shownCalendarIDs == ["home"])
        #expect(stored == ["dentist"])
    }

    @Test func calendarsWithNewIDsAreChosenAnew() async throws {
        addPrivateCalendar()
        await sync.connect()
        try sync.setShown("work", false)
        try sync.setShown("home", true)
        provider.allCalendars = [EventCalendar(id: "new", title: "Calendar", account: "Exchange", isPreselected: true)]
        provider.otherEvents = ["new": [event("again", 0)]]
        sync.refresh()
        #expect(sync.shownCalendarIDs == ["new"])
        #expect(stored == ["again"])
    }

    @Test func hidingACalendarAlsoRemovesItsEventsFarAway() async throws {
        provider.events.append(event("far", 200))
        await sync.connect()
        sync.show(DateInterval(start: event("", 198).start, duration: 7 * 86400))
        sync.show(nil)
        #expect(stored == ["today", "far"])
        try sync.setShown("work", false)
        #expect(stored.isEmpty)
    }

    /// Reading the calendars or, as the second case, only their events fails.
    @Test(arguments: [true, false]) func aChoiceKeepsTheLastKnownEventsWhenReadingFails(failsAtOnce: Bool) async throws {
        addPrivateCalendar()
        provider.events.append(event("far", 200))
        await sync.connect()
        sync.show(DateInterval(start: event("", 198).start, duration: 7 * 86400))
        sync.show(nil)
        #expect(stored == ["today", "far"])
        if failsAtOnce { provider.error = .denied } else { provider.eventsError = .denied }
        try sync.setShown("home", true)
        try sync.setShown("work", false)
        #expect(stored == ["today", "far"])
        #expect(sync.problem == .denied)
        #expect(sync.shownCalendarIDs == ["home"])
        #expect(book.storedSettings?.calendarIDs == ["home"])
        // Once they can be read, nothing is left of the calendar hidden meanwhile, also far away.
        (provider.error, provider.eventsError) = (nil, nil)
        sync.refresh()
        #expect(sync.problem == nil)
        #expect(stored == ["dentist"])
    }

    @Test func aChoiceThatCannotBeSavedChangesNothing() async {
        await sync.connect()
        book.simulatedSaveFailure = DiskFull()
        #expect(throws: DiskFull.self) { try sync.setShown("work", false) }
        #expect(sync.shownCalendarIDs == ["work"])
        #expect(stored == ["today"])
    }

    @Test func aPeriodShownFarAwayIsReadAsWell() async {
        provider.events.append(event("far", 200))
        await sync.connect()
        #expect(stored == ["today"])
        sync.show(DateInterval(start: event("", 198).start, duration: 7 * 86400))
        #expect(stored == ["today", "far"])
        // One within what is read anyway needs no refresh of its own.
        let count = provider.periods.count
        sync.show(DateInterval(start: Self.now, duration: 7 * 86400))
        #expect(provider.periods.count == count)
    }

    @Test func theAppIsToldOnlyAboutChanges() async {
        var changes = 0
        sync.onChange = { changes += 1 }
        await sync.connect()
        let connected = changes
        #expect(connected > 0)
        sync.refresh()
        #expect(changes == connected)
    }
}
