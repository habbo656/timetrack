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
    /// The app calls it about once a minute while it runs, and when it quits.
    public func recordHeartbeat() {
        let now = clock()
        if let heartbeat = storedHeartbeat {
            heartbeat.lastAliveAt = max(heartbeat.lastAliveAt, now)
        } else {
            context.insert(Heartbeat(lastAliveAt: now))
        }
        try? save()
    }

    /// The app launched now. A running Time Entry left by the previous run ends at its last heartbeat (never
    /// before its start); the gap until now becomes pending Away Time, which the user resolves as after a lock.
    /// Without a gap of a whole minute, or without any heartbeat, the Time Entry keeps running.
    public func appLaunched() {
        defer { recordHeartbeat() }
        guard away == nil, let running = runningTimeEntry, let lastAliveAt = storedHeartbeat?.lastAliveAt else { return }
        let end = max(Self.minute(of: lastAliveAt), running.start)
        let now = currentMinute
        guard now > end else { return }
        endRunningTimeEntry(at: end)
        try? save()
        guard !running.isDeleted, running.activity != nil, let stored = running.end else { return }
        away = AwayState(start: stored, since: stored, lastEntry: running, cause: .appNotRunning, returnedAt: now)
    }

    private var storedHeartbeat: Heartbeat? {
        (try? context.fetch(FetchDescriptor<Heartbeat>()))?.first
    }
}
