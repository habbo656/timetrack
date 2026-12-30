import Foundation
import Observation

/// Why a calendar cannot be read.
public enum CalendarError: Error, Equatable, Sendable {
    /// The user left the sign-in. Also when they were told there that an administrator has to approve the app: the
    /// provider cannot always tell the two apart.
    case cancelled
    case needsAdministrator
    /// The account may not read the calendar.
    case refused
    /// The user has to sign in again.
    case signInExpired
    /// No connection, or the provider does not answer.
    case unreachable
    /// The sign-in could not be stored or removed.
    case notStored
}

/// A calendar outside the app (docs/adr/0016), implemented for Microsoft 365 in `App/Calendar/` and faked in tests. It only reads.
@MainActor
public protocol CalendarProvider: AnyObject {
    /// Lets the user sign in and keeps that for later. A failure leaves an earlier sign-in as it was.
    func signIn() async throws(CalendarError)
    /// Forgets the sign-in; does nothing without one.
    func signOut() throws(CalendarError)
    /// All events with time in the period, each occurrence of a recurring one by itself.
    func events(in period: DateInterval) async throws(CalendarError) -> [CalendarEvent]
}

/// Keeps the store's Calendar Events up to date with the connected calendar (ticket #3). Reads two weeks back and four
/// ahead, and the period the Report shows. When reading fails, the last known events stay.
@MainActor
@Observable
public final class CalendarSync {
    public private(set) var isConnected: Bool
    /// While the user signs in.
    public private(set) var isConnecting = false
    /// Why the last attempt to read the events failed.
    public private(set) var problem: CalendarError?
    /// Why the last attempt to connect or to sign in again failed.
    public private(set) var signInProblem: CalendarError?
    /// When the events were last read.
    public private(set) var refreshedAt: Date?
    /// Told when the stored events changed.
    @ObservationIgnored public var onChange: (() -> Void)?

    @ObservationIgnored private let book: ProjectBook
    @ObservationIgnored public let provider: (any CalendarProvider)?
    @ObservationIgnored private var shownPeriod: DateInterval?
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    /// Something was requested that the running refresh may have missed.
    @ObservationIgnored private var needsRefresh = false
    /// The user signed in again, perhaps with another account: the next events replace all known ones.
    @ObservationIgnored private var replacesAll = false
    /// Counts connecting and disconnecting: what was read for an earlier connection is dropped.
    @ObservationIgnored private var connection = 0

    /// `provider` is `nil` in a build that cannot connect any.
    public init(book: ProjectBook, provider: (any CalendarProvider)?) {
        self.book = book
        self.provider = provider
        isConnected = provider != nil && book.storedSettings?.isCalendarConnected == true
        refreshedAt = book.storedSettings?.calendarRefreshedAt
    }

    public var isAvailable: Bool { provider != nil }

    /// Lets the user sign in, for the first time or again, and reads the events. `signInProblem` tells when that failed.
    public func connect() async {
        guard let provider, !isConnecting else { return }
        isConnecting = true
        signInProblem = nil
        do throws(CalendarError) {
            try await provider.signIn()
            do {
                try setConnected(true)
            } catch {
                if !isConnected { try? provider.signOut() }
                throw .notStored
            }
        } catch {
            isConnecting = false
            signInProblem = error
            return
        }
        isConnecting = false
        await refresh()
    }

    /// Removes the sign-in, then the stored events. What was decided about them stays, without titles, so that connecting
    /// again does not offer them once more.
    public func disconnect() throws {
        try provider?.signOut()
        try setConnected(false)
    }

    /// The Report shows this period; `nil`: none with events.
    public func show(_ period: DateInterval?) async {
        guard period != shownPeriod else { return }
        shownPeriod = period
        if periods.count > 1 { await refresh() }
    }

    /// Reads the events again; a request during a refresh runs after it. Not once the sign-in has expired: only the user
    /// can help then.
    public func refresh() async {
        guard isConnected, problem != .signInExpired else { return }
        needsRefresh = true
        if refreshing == nil {
            refreshing = Task {
                while needsRefresh {
                    needsRefresh = false
                    await readEvents()
                }
                refreshing = nil
            }
        }
        await refreshing?.value
    }

    /// The same, but returns after this time at the latest, while the refresh goes on.
    public func refresh(waitingAtMost limit: Duration) async {
        let (done, signal) = AsyncStream<Void>.makeStream()
        Task {
            await refresh()
            signal.finish()
        }
        let timeout = Task {
            try? await Task.sleep(for: limit)
            signal.finish()
        }
        for await _ in done {}
        timeout.cancel()
    }

    // MARK: Internals

    /// What is read: always the time around now, and the shown period when it reaches beyond.
    private var periods: [DateInterval] {
        let now = book.clock(), day: TimeInterval = 24 * 60 * 60
        let around = DateInterval(start: now.addingTimeInterval(-14 * day), end: now.addingTimeInterval(28 * day))
        guard let shownPeriod, shownPeriod.start < around.start || shownPeriod.end > around.end else { return [around] }
        return [around, shownPeriod]
    }

    private func readEvents() async {
        guard let provider, isConnected else { return }
        let connection = connection
        var hasChanged = false
        do {
            let periods = periods
            var events: [[CalendarEvent]] = []
            for period in periods {
                events.append(try await provider.events(in: period))
                guard connection == self.connection else { return }
            }
            if replacesAll {
                hasChanged = try book.storeCalendarEvents(events.flatMap(\.self), from: .distantPast, to: .distantFuture)
                replacesAll = false
            } else {
                for (period, events) in zip(periods, events) where try book.storeCalendarEvents(events, from: period.start, to: period.end) {
                    hasChanged = true
                }
            }
            let now = book.clock()
            book.settingsForChange.calendarRefreshedAt = now
            try book.save()
            refreshedAt = now
            problem = nil
        } catch let error as CalendarError {
            guard connection == self.connection else { return }
            problem = error
        } catch {
            NSLog("Timetrack: cannot store the calendar's events: \(error)")
        }
        if hasChanged { onChange?() }
    }

    /// Signing in again keeps the events until new ones are read; otherwise there are none.
    private func setConnected(_ connected: Bool) throws {
        let isAgain = connected && isConnected
        if !isAgain {
            book.deleteCalendarEvents()
            let settings = book.settingsForChange
            settings.isCalendarConnected = connected
            settings.calendarRefreshedAt = nil
            try book.save()
            refreshedAt = nil
        }
        replacesAll = isAgain
        connection += 1
        isConnected = connected
        problem = nil
        signInProblem = nil
        onChange?()
    }
}
