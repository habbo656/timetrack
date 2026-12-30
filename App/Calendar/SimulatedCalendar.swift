import Foundation
import TimetrackCore

/// Simulates an Outlook calendar for isolated runs and tests; nothing leaves the Mac. Signing in succeeds at once.
@MainActor
final class SimulatedCalendar: CalendarProvider {
    enum State: String {
        case connected, offline, expired, refused, administrator
    }

    var state = State.connected
    var allEvents: [CalendarEvent]

    init(events: [CalendarEvent]) { allEvents = events }

    func signIn() async throws(CalendarError) {
        if state == .administrator { throw .needsAdministrator }
        state = .connected
    }

    func signOut() {}

    func events(in period: DateInterval) async throws(CalendarError) -> [CalendarEvent] {
        switch state {
        case .connected, .administrator: allEvents.filter { $0.start < period.end && $0.end > period.start }
        case .offline: throw .unreachable
        case .expired: throw .signInExpired
        case .refused: throw .refused
        }
    }
}
