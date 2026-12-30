import Foundation
import SwiftData

/// Away Time waiting for the user's answer (GLOSSARY.md): from the moment tracking stopped automatically to the
/// user's return, both to the minute.
public struct AwayTime: Equatable {
    public let start: Date
    public let end: Date
    /// The Activity that was running when tracking stopped.
    public let lastActivity: Activity

    public var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
}

/// Where the user puts the Away Time.
public enum AwayTimeAssignment: Equatable {
    /// Its Time Entry extends over the Away Time.
    case lastActivity
    /// A new or a chosen existing Activity; an existing description and Project combination is reused.
    case activity(description: String, project: Project?)
    /// The Away Time stays untracked.
    case discard
}

/// Why tracking stopped automatically.
enum AwayCause {
    case inactivity, lock, sleep
    /// The app was not running: crash, shutdown, restart or quit with a running Time Entry (AppLaunch.swift).
    case appNotRunning
}

/// Tracking stopped automatically and the user has not answered yet.
struct AwayState {
    /// The stored end of `lastEntry`, to the minute.
    let start: Date
    /// The exact moment the user last left (the last input for inactivity); later input means the user is back.
    var since: Date
    let lastEntry: TimeEntry
    /// Why the user last left.
    var cause: AwayCause
    /// Set while the user is back: then it is the pending Away Time.
    var returnedAt: Date?
    /// The user was asked about it and left again without an answer: it is asked about however short it is.
    var wasAsked = false
    /// Tracking stopped within the minute `lastEntry` started. It is kept without any length until the user has
    /// decided about the Away Time, and discarded then unless it got the Away Time.
    var endedWithinFirstMinute = false
    /// Meetings tracked since the user's return, while the question waits (Meetings.swift). The Away Time ends before them.
    var meetings: Set<UUID> = []
}

/// Away Time (spec #5, stories 17–23): system events end the running Time Entry when the user leaves; on return,
/// short Away Time after a lock or sleep extends it, any other becomes pending Away Time to resolve. Leaving again
/// before answering extends it to the latest return (ticket #92).
/// Not persisted: a quit while away loses only the question; a quit while tracking is recovered at the next
/// launch (AppLaunch.swift).
extension ProjectBook {
    /// Away Time awaiting the user's answer: set once the user is back, `nil` while they are away again.
    public var pendingAwayTime: AwayTime? {
        guard let away, let end = away.returnedAt, let activity = away.lastEntry.activity else { return nil }
        return AwayTime(start: away.start, end: end, lastActivity: activity)
    }

    // MARK: System events

    /// The system's last user input, polled by the app. Input `inactivityMinutes` or more ago ends the running
    /// Time Entry at that input, or means that the user left again without answering the question about the Away Time;
    /// later input is then the user's return.
    /// Ignored while the screen is locked or the Mac sleeps (typing the password is no return), but a booking may end then.
    public func userInputObserved(lastInputAt lastInput: Date) {
        guard !isScreenLocked, !isAsleep else { return leaveAtBookedEnd() }
        // During a call or a booking the user is present without any input; inactivity counts from its end at the earliest.
        let lastInput = max(lastInput, isInCall ? clock() : lastInCallAt, min(bookedEnd ?? .distantPast, clock()))
        defer { observeActivityForReminder(lastInputAt: lastInput) }
        if let away, away.returnedAt == nil {
            // The app derives the moment from the idle time, so the same input varies by microseconds between polls.
            if away.cause == .inactivity, lastInput.timeIntervalSince(away.since) > 1 { userReturned(at: Self.minute(of: lastInput)) }
            return
        }
        guard away != nil || runningTimeEntry != nil, clock().timeIntervalSince(lastInput) >= Double(inactivityMinutes) * 60 else { return }
        leave(at: lastInput, cause: .inactivity)
    }

    /// Ends the running Time Entry now, or during a call or a booking when that ends.
    public func screenLocked() {
        isScreenLocked = true
        endStretchOfActivity()
        if !isInCall { leave(at: clock(), cause: .lock) }
    }

    /// The user is back now, unless the Mac still sleeps.
    public func screenUnlocked() {
        leaveAtBookedEnd()
        isScreenLocked = false
        if !isAsleep { userReturned(at: currentMinute) }
    }

    /// Ends the running Time Entry now, or during a booking when that ends.
    public func systemWillSleep() {
        isAsleep = true
        endStretchOfActivity()
        endCallForSleep()
        leave(at: clock(), cause: .sleep)
    }

    /// The user is back now, unless the screen is locked: then at the unlock.
    public func systemDidWake() {
        leaveAtBookedEnd()
        isAsleep = false
        if !isScreenLocked { userReturned(at: currentMinute) }
    }

    // MARK: Resolving

    /// Assigns the pending Away Time, then keeps tracking the assigned Activity (the last one on discard) or
    /// stops at the return. Tracking resumes from the Away Time (from the return on discard), so the time spent
    /// answering counts towards it, but for a meeting meanwhile, after which it goes on. Does nothing without pending Away Time. When saving fails, the question stays.
    public func resolveAwayTime(_ assignment: AwayTimeAssignment, thenTracking: Bool) throws {
        try restoringStateOnFailure { try assignAwayTime(assignment, thenTracking: thenTracking) }
    }

    private func assignAwayTime(_ assignment: AwayTimeAssignment, thenTracking: Bool) throws {
        guard let away, let end = away.returnedAt, let lastActivity = away.lastEntry.activity else { return }
        var assignment = assignment
        if case let .activity(description, project) = assignment, Self.isSame(lastActivity, description: description, project: project) {
            assignment = .lastActivity
        }
        endLeftTimeEntry()
        let meetings = away.meetings.compactMap(timeEntry)
        // Tracking goes on until now, or until the first meeting.
        let trackedUntil = thenTracking ? meetings.map(\.start).min() : end
        let tracked: Activity
        switch assignment {
        case .lastActivity:
            tracked = lastActivity
            away.lastEntry.end = trackedUntil
        case let .activity(description, project):
            tracked = findOrInsertActivity(description: description, project: project)
            let entry = TimeEntry(activity: tracked, start: away.start)
            entry.end = trackedUntil
            context.insert(entry)
        case .discard:
            tracked = lastActivity
            if thenTracking, trackedUntil != end {
                let entry = TimeEntry(activity: tracked, start: end)
                entry.end = trackedUntil
                context.insert(entry)
            }
        }
        if thenTracking, !meetings.isEmpty { continueAfterMeetings(tracked, lastEnd: meetings.compactMap(\.end).max()) }
        // Tracking goes on with it: nothing to discard.
        if away.lastEntry.end == nil { self.away = nil } else { discardAway() }
        try save()
    }

    // MARK: Settings

    /// Idle minutes after which tracking stops (default 10).
    public var inactivityMinutes: Int {
        storedSettings?.inactivityMinutes ?? 10
    }

    public func setInactivityMinutes(_ minutes: Int) throws {
        settingsForChange.inactivityMinutes = max(minutes, 1)
        try save()
    }

    /// Away Time after a lock or sleep shorter than this goes to the running Time Entry without asking (default 5).
    public var shortAwayMinutes: Int {
        storedSettings?.shortAwayMinutes ?? 5
    }

    public func setShortAwayMinutes(_ minutes: Int) throws {
        settingsForChange.shortAwayMinutes = max(minutes, 0)
        try save()
    }

    // MARK: Internals

    /// Ends the running Time Entry at `moment`, but not before its booked end, and waits for the user's return. While a question about Away Time waits,
    /// the user leaves again: the Away Time goes on until the next return. Nothing happens while idle,
    /// and while already away.
    func leave(at moment: Date, cause: AwayCause) {
        if var again = away {
            // After a meeting, the question stays about the time before it.
            guard again.returnedAt != nil, again.meetings.isEmpty else { return }
            again.returnedAt = nil
            again.since = moment
            again.cause = cause
            again.wasAsked = true
            away = again
            return
        }
        guard let running = runningTimeEntry else { return }
        var moment = moment
        if let bookedEnd, moment < bookedEnd {
            // Until then nothing happens; still away at the booked end, the user leaves there (`leaveAtBookedEnd`).
            guard bookedEnd <= clock() else { return }
            moment = bookedEnd
        }
        away = endRunningTimeEntryForAway(running, at: Self.minute(of: moment), since: moment, cause: cause)
        // When this fails, the Time Entry still runs in the store; the user's answer ends it (`endLeftTimeEntry`).
        _ = saveUnattended("the end of a Time Entry")
    }

    /// Ends the running Time Entry, which nobody stopped by hand: one ended within the minute it started is kept for
    /// the question about the Away Time (ticket #100). Does not save. `nil` without an Activity to ask about.
    func endRunningTimeEntryForAway(_ running: TimeEntry, at moment: Date, since: Date, cause: AwayCause,
                                    returnedAt: Date? = nil) -> AwayState? {
        let end = max(moment, running.start)
        running.end = end
        guard running.activity != nil else { return nil }
        return AwayState(start: end, since: since, lastEntry: running, cause: cause, returnedAt: returnedAt,
                         endedWithinFirstMinute: moment == running.start)
    }

    /// Forgets the Away Time, and discards the Time Entry the user left when it still has no length. Does not save.
    func discardAway() {
        guard let away else { return }
        endLeftTimeEntry()
        self.away = nil
        if away.endedWithinFirstMinute, away.lastEntry.end == away.lastEntry.start { discard(away.lastEntry) }
    }

    /// Short Away Time after a lock or sleep resumes the last Time Entry; any other waits for the user's answer.
    func userReturned(at moment: Date) {
        guard var away, away.returnedAt == nil else { return }
        let moment = max(moment, away.start)
        if !away.wasAsked, away.cause != .inactivity, moment.timeIntervalSince(away.start) < Double(shortAwayMinutes) * 60 {
            away.lastEntry.end = nil
            if saveUnattended("that a Time Entry goes on") {
                self.away = nil
                return
            }
            // It cannot go on by itself: the user is asked, and learns there when saving still fails.
        }
        away.returnedAt = moment
        self.away = away
    }

    /// The Time Entry the user left still runs when its end could not be saved then. Does not save.
    private func endLeftTimeEntry() {
        if let away, away.lastEntry.end == nil { away.lastEntry.end = away.start }
    }

    static func minute(of moment: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (moment.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }
}
