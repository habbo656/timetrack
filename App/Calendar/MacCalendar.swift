import EventKit
import TimetrackCore

/// The Outlook calendar as macOS knows it: the calendars of the Microsoft Exchange accounts in System Settings › Internet
/// Accounts, read with EventKit (docs/adr/0016). Never saves anything there.
@MainActor
final class MacCalendar: CalendarProvider {
    private lazy var store = EKEventStore()

    func requestAccess() async throws(CalendarError) {
        if EKEventStore.authorizationStatus(for: .event) != .fullAccess {
            // Asks only when the user has not answered yet.
            let isAllowed = await withCheckedContinuation { continuation in
                store.requestFullAccessToEvents { @Sendable isAllowed, error in
                    if let error { NSLog("Timetrack: no access to the calendars: \(error)") }
                    continuation.resume(returning: isAllowed)
                }
            }
            guard isAllowed else { throw .denied }
        }
        _ = try calendars()
    }

    func events(in period: DateInterval) throws(CalendarError) -> [CalendarEvent] {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: break
        case .notDetermined: throw .notAllowedYet
        default: throw .denied
        }
        let calendars = try calendars()
        let events = store.events(matching: store.predicateForEvents(withStart: period.start, end: period.end, calendars: calendars))
            .compactMap(CalendarEvent.init)
        // For the next time: macOS fetches in the background what it does not know yet.
        store.refreshSourcesIfNecessary()
        return events
    }

    /// Those of the user, not of colleagues who gave them access.
    private func calendars() throws(CalendarError) -> [EKCalendar] {
        // Otherwise the accounts are those from before the access was allowed.
        store.reset()
        let calendars = store.calendars(for: .event).filter { $0.source?.sourceType == .exchange && $0.source?.isDelegate == false }
        guard !calendars.isEmpty else { throw .noAccount }
        return calendars
    }
}

extension CalendarEvent {
    init?(_ event: EKEvent) {
        guard let start = event.startDate, let end = event.endDate,
              let itemID = event.calendarItemExternalIdentifier ?? event.eventIdentifier else { return nil }
        self.init(itemID: itemID, title: event.title, start: start, end: end,
                  occurrence: event.hasRecurrenceRules || event.isDetached ? event.occurrenceDate ?? start : nil)
        isAllDay = event.isAllDay
        isCancelled = event.status == .canceled
        isDeclined = event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
    }

    /// `itemID` is the same for all occurrences of a recurring event; `occurrence` is when this one was planned at first, so
    /// that it stays the same event when it is moved. `nil` for a single event.
    init(itemID: String, title: String?, start: Date, end: Date, occurrence: Date?) {
        let words = (title ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // macOS appends the occurrence to the id of one that was changed by itself.
        let seriesID = occurrence == nil ? nil : itemID.range(of: "/RID=").map { String(itemID[..<$0.lowerBound]) } ?? itemID
        self.init(id: occurrence.map { "\(seriesID ?? itemID) \(Int($0.timeIntervalSince1970))" } ?? itemID,
                  title: words.isEmpty ? String(localized: "Untitled event", comment: "A calendar event without a title") : words,
                  start: start, end: end, seriesID: seriesID)
    }
}
