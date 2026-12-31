import Foundation
import Observation

/// Why the calendar cannot be read.
public enum CalendarError: Error, Equatable, Sendable {
    /// macOS has to ask the user, also again after an update (docs/adr/0016).
    case notAllowedYet
    /// The user or an administrator does not allow the access.
    case denied
    /// There is no calendar on this Mac.
    case noCalendar
    /// The connection could not be stored.
    case notStored
}

/// One of the user's calendars, whose events they can show.
public struct EventCalendar: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    /// The name of the account it belongs to.
    public let account: String
    /// Probably the one for work: shown until the user chooses.
    public let isPreselected: Bool

    public init(id: String, title: String, account: String, isPreselected: Bool) {
        self.id = id
        self.title = title
        self.account = account
        self.isPreselected = isPreselected
    }
}

/// The calendars outside the app (docs/adr/0016), implemented with EventKit in `App/Calendar/` and faked in tests. It only reads.
@MainActor
public protocol CalendarProvider: AnyObject {
    /// Lets macOS ask the user when it has to.
    func requestAccess() async throws(CalendarError)
    /// All calendars there are, in the order to list them. Never asks the user.
    func calendars() throws(CalendarError) -> [EventCalendar]
    /// All events of these calendars with time in the period, each occurrence of a recurring one by itself. Never asks the user.
    func events(in period: DateInterval, of calendarIDs: Set<EventCalendar.ID>) throws(CalendarError) -> [CalendarEvent]
}

/// Keeps the store's Calendar Events up to date with the calendars the user shows (ticket #3). Reads two weeks back and four
/// ahead, and the period the Report shows. When reading fails, the last known events stay.
@MainActor
@Observable
public final class CalendarSync {
    public private(set) var isConnected: Bool
    /// While macOS asks the user.
    public private(set) var isConnecting = false
    /// Why the last attempt to connect or to read the events failed.
    public private(set) var problem: CalendarError?
    /// All there are, as last read.
    public private(set) var calendars: [EventCalendar] = []
    /// `nil` until the user chooses.
    private var chosenIDs: Set<EventCalendar.ID>?
    /// Told when the stored events changed.
    @ObservationIgnored public var onChange: (() -> Void)?

    @ObservationIgnored public let provider: any CalendarProvider
    @ObservationIgnored private let book: ProjectBook
    @ObservationIgnored private var shownPeriod: DateInterval?
    /// Set until the events were read after another choice of calendars: then they replace all stored ones, also those of
    /// periods that are not read again.
    @ObservationIgnored private var replacesAll = false

    public init(book: ProjectBook, provider: any CalendarProvider) {
        self.book = book
        self.provider = provider
        isConnected = book.storedSettings?.isCalendarConnected == true
        chosenIDs = book.storedSettings?.calendarIDs.map(Set.init)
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

    /// The calendars whose events are shown: those the user chose, before that the preselected ones, or all without any. Also
    /// when none of the chosen ones is left, since macOS can give them new ids.
    public var shownCalendarIDs: Set<EventCalendar.ID> {
        let all = Set(calendars.map(\.id))
        if let chosenIDs, chosenIDs.isEmpty || !chosenIDs.isDisjoint(with: all) { return chosenIDs.intersection(all) }
        let preselected = Set(calendars.filter(\.isPreselected).map(\.id))
        return preselected.isEmpty ? all : preselected
    }

    /// The stored events stay until those of the new choice are read (docs/adr/0016).
    public func setShown(_ id: EventCalendar.ID, _ isShown: Bool) throws {
        var ids = shownCalendarIDs
        if isShown { ids.insert(id) } else { ids.remove(id) }
        book.settingsForChange.calendarIDs = ids.sorted()
        try book.save()
        chosenIDs = ids
        replacesAll = true
        refresh()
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
            calendars = try provider.calendars()
            // All are read before any is stored, so that a failure leaves the stored ones as they are.
            var read: [(period: DateInterval, events: [CalendarEvent])] = []
            for period in periods { read.append((period, try provider.events(in: period, of: shownCalendarIDs))) }
            if replacesAll { read = [(DateInterval(start: .distantPast, end: .distantFuture), read.flatMap(\.events))] }
            for (period, events) in read {
                if try book.storeCalendarEvents(events, from: period.start, to: period.end) { hasChanged = true }
            }
            replacesAll = false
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
