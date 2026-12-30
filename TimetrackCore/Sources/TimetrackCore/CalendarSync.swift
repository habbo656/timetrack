import Foundation
import Observation

/// Why the calendar cannot be read.
public enum CalendarError: Error, Equatable, Sendable {
    /// macOS has to ask the user, also again after an update (docs/adr/0016).
    case notAllowedYet
    /// The user or an administrator does not allow the access.
    case denied
    /// macOS knows no account whose events the app shows.
    case noAccount
    /// The connection could not be stored.
    case notStored
}

/// The calendar outside the app (docs/adr/0016), implemented with EventKit in `App/Calendar/` and faked in tests. It only reads.
@MainActor
public protocol CalendarProvider: AnyObject {
    /// Lets macOS ask the user when it has to.
    func requestAccess() async throws(CalendarError)
    /// All events with time in the period, each occurrence of a recurring one by itself. Never asks the user.
    func events(in period: DateInterval) throws(CalendarError) -> [CalendarEvent]
}

/// Keeps the store's Calendar Events up to date with the connected calendar (ticket #3). Reads two weeks back and four
/// ahead, and the period the Report shows. When reading fails, the last known events stay.
@MainActor
@Observable
public final class CalendarSync {
    public private(set) var isConnected: Bool
    /// While macOS asks the user.
    public private(set) var isConnecting = false
    /// Why the last attempt to connect or to read the events failed.
    public private(set) var problem: CalendarError?
    /// Told when the stored events changed.
    @ObservationIgnored public var onChange: (() -> Void)?

    @ObservationIgnored public let provider: any CalendarProvider
    @ObservationIgnored private let book: ProjectBook
    @ObservationIgnored private var shownPeriod: DateInterval?

    public init(book: ProjectBook, provider: any CalendarProvider) {
        self.book = book
        self.provider = provider
        isConnected = book.storedSettings?.isCalendarConnected == true
    }

    /// Asks for access, for the first time or again, and reads the events. `problem` tells when that failed.
    public func connect() async {
        guard !isConnecting else { return }
        isConnecting = true
        problem = nil
        defer { isConnecting = false }
        do throws(CalendarError) {
            try await provider.requestAccess()
            if !isConnected {
                do { try setConnected(true) } catch { throw .notStored }
            }
        } catch {
            problem = error
            return
        }
        refresh()
    }

    /// Removes the stored events. What was decided about them stays, without titles, so that connecting again does not
    /// offer them once more. The access itself can be withdrawn only in System Settings.
    public func disconnect() throws {
        try setConnected(false)
        problem = nil
    }

    /// The Report shows this period; `nil`: none with events.
    public func show(_ period: DateInterval?) {
        guard period != shownPeriod else { return }
        shownPeriod = period
        if periods.count > 1 { refresh() }
    }

    /// Reads the events again.
    public func refresh() {
        guard isConnected else { return }
        var hasChanged = false
        do {
            for period in periods {
                let events = try provider.events(in: period)
                if try book.storeCalendarEvents(events, from: period.start, to: period.end) { hasChanged = true }
            }
            problem = nil
        } catch let error as CalendarError {
            problem = error
        } catch {
            NSLog("Timetrack: cannot store the calendar's events: \(error)")
        }
        if hasChanged { onChange?() }
    }

    // MARK: Internals

    /// What is read: always the time around now, and the shown period when it reaches beyond.
    private var periods: [DateInterval] {
        let now = book.clock(), day: TimeInterval = 24 * 60 * 60
        let around = DateInterval(start: now.addingTimeInterval(-14 * day), end: now.addingTimeInterval(28 * day))
        guard let shownPeriod, shownPeriod.start < around.start || shownPeriod.end > around.end else { return [around] }
        return [around, shownPeriod]
    }

    private func setConnected(_ connected: Bool) throws {
        book.deleteCalendarEvents()
        book.settingsForChange.isCalendarConnected = connected
        try book.save()
        isConnected = connected
        onChange?()
    }
}
