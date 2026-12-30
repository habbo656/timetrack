import Foundation
import TimetrackCore

/// Simulates the Outlook calendar of macOS for isolated runs and tests, which never read the user's. macOS allows the access
/// at once.
@MainActor
final class SimulatedCalendar: CalendarProvider {
    enum State: String {
        case connected, denied
        /// macOS has to ask again, as after an update.
        case update
        case noAccount = "no-account"
    }

    var state = State.connected
    var allEvents: [CalendarEvent]

    init(events: [CalendarEvent]) { allEvents = events }

    func requestAccess() async throws(CalendarError) {
        if state == .noAccount { throw .noAccount }
        state = .connected
    }

    func events(in period: DateInterval) throws(CalendarError) -> [CalendarEvent] {
        switch state {
        case .connected: allEvents.filter { $0.start < period.end && $0.end > period.start }
        case .denied: throw .denied
        case .update: throw .notAllowedYet
        case .noAccount: throw .noAccount
        }
    }
}
