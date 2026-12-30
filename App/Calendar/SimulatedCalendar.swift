import Foundation
import TimetrackCore

/// Simulates the calendars of macOS for isolated runs and tests, which never read the user's. macOS allows the access
/// at once.
@MainActor
final class SimulatedCalendar: CalendarProvider {
    enum State: String {
        case connected, denied
        /// macOS has to ask again, as after an update.
        case update
        case noCalendar = "no-calendar"
    }

    var state = State.connected
    /// All in the calendar for work; the private one has none.
    var allEvents: [CalendarEvent]

    init(events: [CalendarEvent]) { allEvents = events }

    func requestAccess() async throws(CalendarError) {
        if state == .noCalendar { throw .noCalendar }
        state = .connected
    }

    func calendars() throws(CalendarError) -> [EventCalendar] {
        switch state {
        case .connected: [EventCalendar(id: "work", title: "Acme", account: "Exchange", isPreselected: true),
                          EventCalendar(id: "private", title: "Family", account: "iCloud", isPreselected: false)]
        case .denied: throw .denied
        case .update: throw .notAllowedYet
        case .noCalendar: throw .noCalendar
        }
    }

    func events(in period: DateInterval, of calendarIDs: Set<EventCalendar.ID>) -> [CalendarEvent] {
        calendarIDs.contains("work") ? allEvents.filter { $0.start < period.end && $0.end > period.start } : []
    }
}
