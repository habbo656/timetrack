import Foundation
import SwiftData

/// The time until which the running Time Entry is booked. At most one record in the store. It belongs to whatever runs, so
/// that splitting, merging and undoing in the Report need no care for it; starting or stopping by hand removes it.
@Model
final class StoredBooking {
    var until: Date

    init(until: Date) {
        self.until = until
    }
}

/// Booking the running Time Entry until a time (ticket #58): until then neither inactivity, a screen lock, sleep nor a
/// meeting stops it. It stays an ordinary running Time Entry, so tracked time never lies in the future. When the user is
/// still away at the booked end, the Away Time starts there (`leave`).
extension ProjectBook {
    /// The booked end of the running Time Entry; `nil` without one and once it has passed.
    public var bookedUntil: Date? {
        bookedEnd.flatMap { $0 > clock() ? $0 : nil }
    }

    /// Books the running Time Entry until `end`, to the minute, instead of any earlier booking. Does nothing while idle and
    /// for a time that has passed. A meeting being tracked goes on after its call, too.
    public func book(until end: Date) throws {
        let end = Self.minute(of: end)
        guard runningTimeEntry != nil, end > clock() else { return }
        try restoringStateOnFailure {
            deleteBooking()
            context.insert(StoredBooking(until: end))
            call?.isBooked = true
            try save()
        }
    }

    /// The Time Entry keeps running, and stops by itself again as usual; a call going on is tracked as if never booked.
    public func removeBooking() throws {
        try restoringStateOnFailure {
            deleteBooking()
            call?.isBooked = false
            try save()
        }
    }

    /// The times offered for a booking: the next eight half hours of the local clock.
    public func bookingTimes(calendar: Calendar) -> [Date] {
        let now = clock(), step: TimeInterval = 30 * 60
        // Not every time zone is offset by whole half hours.
        let offset = TimeInterval(calendar.timeZone.secondsFromGMT(for: now))
        let last = ((now.timeIntervalSinceReferenceDate + offset) / step).rounded(.down) * step - offset
        return (1...8).map { Date(timeIntervalSinceReferenceDate: last + Double($0) * step) }
    }

    // MARK: Internals

    /// The booked end of the running Time Entry, also once it has passed.
    var bookedEnd: Date? {
        guard runningTimeEntry != nil else { return nil }
        return fetch(FetchDescriptor<StoredBooking>()).first?.until
    }

    /// Up to here a booking counts the user as present, whatever they do; `distantPast` without one.
    var presentByBookingUntil: Date { min(bookedEnd ?? .distantPast, clock()) }

    /// Does not save.
    func deleteBooking() {
        for booking in fetch(FetchDescriptor<StoredBooking>()) { context.delete(booking) }
    }

    /// The user left during the booking and is still away at its end: the running Time Entry ends there.
    func leaveAtBookedEnd() {
        guard isAsleep || isScreenLocked, call == nil, let bookedEnd, bookedEnd <= clock() else { return }
        leave(at: bookedEnd, cause: isAsleep ? .sleep : .lock)
    }
}
