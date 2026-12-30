import Foundation
import SwiftData

/// The last moment the app is known to have run, written regularly while it runs (`recordHeartbeat`).
/// One record in the store, like the settings.
@Model
final class Heartbeat {
    var lastAliveAt: Date

    init(lastAliveAt: Date) {
        self.lastAliveAt = lastAliveAt
    }
}

/// Crash and shutdown recovery (spec #5, stories 19 and 25; ticket #19). The app records a heartbeat regularly;
/// launching again with a Time Entry still running means the app ended without stopping it (crash, shutdown,
/// restart, quit): the Time Entry ends at the last heartbeat and the gap until the launch becomes pending Away Time.
extension ProjectBook {
    /// The app runs now; persisted, so that the next launch knows when a crash or shutdown happened.
    /// The app calls it about once a minute while it runs, and when it quits. It follows the clock back, too: one that
    /// was ahead once must not leave a heartbeat in the future (ticket #99).
    public func recordHeartbeat() {
        let now = clock()
        if let heartbeat = storedHeartbeat {
            heartbeat.lastAliveAt = now
        } else {
            context.insert(Heartbeat(lastAliveAt: now))
        }
        _ = saveUnattended("the heartbeat")
    }

    /// The app launched now. A running Time Entry left by the previous run ends at its last heartbeat (never
    /// before its start); the gap until now becomes pending Away Time, which the user resolves as after a lock.
    /// A booked one ends at its booked end at the earliest, and keeps running before that (Booking.swift).
    /// A heartbeat in the future, from a clock that was ahead, tells nothing: the gap then starts with the Time Entry.
    /// Without a gap of a whole minute, or without any heartbeat, the Time Entry keeps running.
    public func appLaunched() {
        defer { recordHeartbeat() }
        guard away == nil, let running = runningTimeEntry, let lastAliveAt = storedHeartbeat?.lastAliveAt else { return }
        // Up to a minute ahead is a clock adjusted slightly, with the app running until now.
        let isHeartbeatUnknown = lastAliveAt.timeIntervalSince(clock()) > 60
        let now = currentMinute
        // The time up to the booked end counts as tracked, whether the app ran or not.
        let end = isHeartbeatUnknown ? running.start : max(Self.minute(of: lastAliveAt), running.start, min(bookedEnd ?? .distantPast, now))
        guard now > end else { return }
        away = endRunningTimeEntryForAway(running, at: end, since: end, cause: .appNotRunning, returnedAt: now)
        if isHeartbeatUnknown {
            // Its real length is unknown, so it is not one that ended within its first minute.
            away?.endedWithinFirstMinute = false
            // Made with the same wrong clock.
            deleteBooking()
        }
        // When this fails, the Time Entry still runs in the store; the user's answer ends it (`endLeftTimeEntry`).
        _ = saveUnattended("the end of a Time Entry")
    }

    private var storedHeartbeat: Heartbeat? {
        fetch(FetchDescriptor<Heartbeat>()).first
    }
}
