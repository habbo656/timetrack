import Foundation
import Testing
@testable import TimetrackCore // only to make saving fail

/// Answers with `events` or fails with `error`; `whileReading` runs before an answer.
@MainActor
final class FakeCalendar: CalendarProvider {
    var events: [CalendarEvent] = []
    var signInError: CalendarError?
    var signOutError: CalendarError?
    var error: CalendarError?
    var isSignedIn = false
    var whileReading: (() async -> Void)?
    private(set) var periods: [DateInterval] = []

    func signIn() async throws(CalendarError) {
        if let signInError { throw signInError }
        isSignedIn = true
        error = nil
    }

    func signOut() throws(CalendarError) {
        if let signOutError { throw signOutError }
        isSignedIn = false
    }

    func events(in period: DateInterval) async throws(CalendarError) -> [CalendarEvent] {
        periods.append(period)
        let answer = events
        await whileReading?()
        if let error { throw error }
        return answer.filter { $0.start < period.end && $0.end > period.start }
    }
}

/// Keeping the stored events up to date (ticket #3). It is Monday, 9:00.
@MainActor
struct CalendarSyncTests {
    struct DiskFull: Error {}
    static let now = ReportTests.monday.addingTimeInterval(9 * 3600)
    let clock = TestClock(now: now)
    let book: ProjectBook
    let provider = FakeCalendar()
    let sync: CalendarSync

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        sync = CalendarSync(book: book, provider: provider)
        provider.events = [event("today", 0)]
    }

    func event(_ id: String, _ day: Double) -> CalendarEvent {
        let start = Self.now.addingTimeInterval(day * 86400)
        return CalendarEvent(id: id, title: id, start: start, end: start.addingTimeInterval(3600), seriesID: nil)
    }

    var stored: [String] { book.calendarEvents(from: .distantPast, to: .distantFuture).map(\.id) }

    @Test func connectingReadsTheEvents() async throws {
        await sync.refresh()
        #expect(provider.periods.isEmpty)
        #expect(!sync.isConnected)
        await sync.connect()
        #expect(sync.isConnected)
        #expect(stored == ["today"])
        #expect(sync.refreshedAt == Self.now)
        #expect(sync.problem == nil)
        // Also after a restart.
        let restarted = CalendarSync(book: book, provider: provider)
        #expect(restarted.isConnected)
        #expect(restarted.refreshedAt == Self.now)
    }

    @Test func aRefusedSignInConnectsNothing() async {
        provider.signInError = .needsAdministrator
        await sync.connect()
        #expect(!sync.isConnected)
        #expect(sync.signInProblem == .needsAdministrator)
        #expect(!sync.isConnecting)
        provider.signInError = nil
        await sync.connect()
        #expect(sync.signInProblem == nil)
    }

    @Test func disconnectingRemovesTheSignInAndTheEvents() async throws {
        await sync.connect()
        try sync.disconnect()
        #expect(!sync.isConnected)
        #expect(!provider.isSignedIn)
        #expect(stored.isEmpty)
        #expect(sync.refreshedAt == nil)
        #expect(!CalendarSync(book: book, provider: provider).isConnected)
    }

    @Test func aFailedDisconnectStaysConnectedAndCanBeRepeated() async throws {
        await sync.connect()
        provider.signOutError = .notStored
        #expect(throws: CalendarError.notStored) { try sync.disconnect() }
        #expect(sync.isConnected)
        provider.signOutError = nil
        book.simulatedSaveFailure = DiskFull()
        #expect(throws: DiskFull.self) { try sync.disconnect() }
        // Never the other way round: a sign-in that stays behind.
        #expect(!provider.isSignedIn)
        #expect(sync.isConnected)
        #expect(stored == ["today"])
        book.simulatedSaveFailure = nil
        try sync.disconnect()
        #expect(!sync.isConnected)
        #expect(stored.isEmpty)
    }

    @Test func aConnectionThatCannotBeStoredLeavesNoSignIn() async {
        book.simulatedSaveFailure = DiskFull()
        await sync.connect()
        #expect(!sync.isConnected)
        #expect(!provider.isSignedIn)
        #expect(sync.signInProblem == .notStored)
    }

    @Test func eventsReadWhileDisconnectingAreDropped() async throws {
        await sync.connect()
        provider.whileReading = { [sync] in try? sync.disconnect() }
        await sync.refresh()
        #expect(stored.isEmpty)
        #expect(sync.refreshedAt == nil)
    }

    @Test func offlineTheLastKnownEventsStay() async {
        await sync.connect()
        clock.now += 600
        provider.error = .unreachable
        await sync.refresh()
        #expect(stored == ["today"])
        #expect(sync.problem == .unreachable)
        #expect(sync.refreshedAt == Self.now)
        provider.error = nil
        await sync.refresh()
        #expect(sync.problem == nil)
        #expect(sync.refreshedAt == clock.now)
    }

    @Test func anExpiredSignInIsNotTriedAgainUntilTheUserSignsIn() async {
        await sync.connect()
        provider.error = .signInExpired
        await sync.refresh()
        let count = provider.periods.count
        await sync.refresh()
        #expect(provider.periods.count == count)
        #expect(sync.isConnected)
        #expect(sync.problem == .signInExpired)
        #expect(stored == ["today"])
        // The user closes Microsoft's page: nothing changes.
        provider.signInError = .cancelled
        await sync.connect()
        #expect(sync.problem == .signInExpired)
        // It may have asked for an administrator's approval.
        #expect(sync.signInProblem == .cancelled)
        #expect(stored == ["today"])
        provider.signInError = nil
        await sync.connect()
        #expect(sync.problem == nil)
        #expect(sync.signInProblem == nil)
    }

    @Test func signingInAgainKeepsTheEventsUntilNewOnesAreRead() async {
        provider.events.append(event("far", 200))
        await sync.show(DateInterval(start: event("", 198).start, duration: 7 * 86400))
        await sync.connect()
        await sync.show(nil)
        #expect(stored == ["today", "far"])
        provider.whileReading = { [provider] in provider.error = .unreachable }
        await sync.connect()
        #expect(stored == ["today", "far"])
        // Perhaps another account: none of the earlier ones stays, wherever it lies.
        provider.whileReading = nil
        provider.error = nil
        provider.events = [event("other", 0)]
        await sync.refresh()
        #expect(stored == ["other"])
    }

    @Test func aPeriodShownFarAwayIsReadAsWell() async {
        provider.events.append(event("far", 200))
        await sync.connect()
        #expect(stored == ["today"])
        await sync.show(DateInterval(start: event("", 198).start, duration: 7 * 86400))
        #expect(stored == ["today", "far"])
        // One within what is read anyway needs no refresh of its own.
        let count = provider.periods.count
        await sync.show(DateInterval(start: Self.now, duration: 7 * 86400))
        #expect(provider.periods.count == count)
    }

    @Test func aRequestDuringARefreshRunsAfterIt() async {
        await sync.connect()
        var hasAsked = false
        provider.whileReading = { [sync, provider] in
            guard !hasAsked else { return }
            hasAsked = true
            provider.events = [event("new", 1)]
            Task { await sync.refresh() }
            await Task.yield()
        }
        await sync.refresh()
        #expect(stored == ["new"])
    }

    @Test func waitingForARefreshIsLimited() async {
        await sync.connect()
        provider.whileReading = { try? await Task.sleep(for: .seconds(5)) }
        let start = ContinuousClock.now
        await sync.refresh(waitingAtMost: .milliseconds(50))
        #expect(ContinuousClock.now - start < .seconds(2))
    }

    @Test func theAppIsToldOnlyAboutChanges() async {
        var changes = 0
        sync.onChange = { changes += 1 }
        await sync.connect()
        let connected = changes
        #expect(connected > 0)
        await sync.refresh()
        #expect(changes == connected)
    }

    @Test func withoutAProviderThereIsNothingToConnect() async {
        let sync = CalendarSync(book: book, provider: nil)
        #expect(!sync.isAvailable)
        await sync.connect()
        #expect(!sync.isConnected)
    }
}
