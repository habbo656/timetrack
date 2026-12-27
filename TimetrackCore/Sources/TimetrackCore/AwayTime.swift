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
    /// Ignored while the screen is locked or the Mac sleeps (typing the password is no return).
    public func userInputObserved(lastInputAt lastInput: Date) {
        guard !isScreenLocked, !isAsleep else { return }
        defer { observeActivityForReminder(lastInputAt: lastInput) }
        if let away, away.returnedAt == nil {
            // The app derives the moment from the idle time, so the same input varies by microseconds between polls.
            if away.cause == .inactivity, lastInput.timeIntervalSince(away.since) > 1 { userReturned(at: Self.minute(of: lastInput)) }
            return
        }
        guard away != nil || runningTimeEntry != nil, clock().timeIntervalSince(lastInput) >= Double(inactivityMinutes) * 60 else { return }
        leave(at: lastInput, cause: .inactivity)
    }

    /// Ends the running Time Entry now.
    public func screenLocked() {
        isScreenLocked = true
        endStretchOfActivity()
        leave(at: clock(), cause: .lock)
    }

    /// The user is back now, unless the Mac still sleeps.
    public func screenUnlocked() {
        isScreenLocked = false
        if !isAsleep { userReturned(at: currentMinute) }
    }

    /// Ends the running Time Entry now.
    public func systemWillSleep() {
        isAsleep = true
        endStretchOfActivity()
        leave(at: clock(), cause: .sleep)
    }

    /// The user is back now, unless the screen is locked: then at the unlock.
    public func systemDidWake() {
        isAsleep = false
        if !isScreenLocked { userReturned(at: currentMinute) }
    }

    // MARK: Resolving

    /// Assigns the pending Away Time, then keeps tracking the assigned Activity (the last one on discard) or
    /// stops at the return. Tracking resumes from the Away Time (from the return on discard), so the time spent
    /// answering counts towards it. Does nothing without pending Away Time.
    public func resolveAwayTime(_ assignment: AwayTimeAssignment, thenTracking: Bool) throws {
        guard let away, let end = away.returnedAt, let lastActivity = away.lastEntry.activity else { return }
        var assignment = assignment
        if case let .activity(description, project) = assignment, Self.isSame(lastActivity, description: description, project: project) {
            assignment = .lastActivity
        }
        switch assignment {
        case .lastActivity:
            away.lastEntry.end = thenTracking ? nil : end
        case let .activity(description, project):
            let activity = findOrInsertActivity(description: description, project: project)
            let entry = TimeEntry(activity: activity, start: away.start)
            entry.end = thenTracking ? nil : end
            context.insert(entry)
        case .discard:
            if thenTracking { context.insert(TimeEntry(activity: lastActivity, start: end)) }
        }
        self.away = nil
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

    /// Ends the running Time Entry at `moment` and waits for the user's return. While a question about Away Time waits,
    /// the user leaves again: the Away Time goes on until the next return. Nothing happens while idle,
    /// while already away, or when the Time Entry is discarded for lasting under a minute.
    private func leave(at moment: Date, cause: AwayCause) {
        if var again = away {
            guard again.returnedAt != nil else { return }
            again.returnedAt = nil
            again.since = moment
            again.cause = cause
            again.wasAsked = true
            away = again
            return
        }
        guard let running = runningTimeEntry else { return }
        endRunningTimeEntry(at: Self.minute(of: moment))
        try? save()
        guard !running.isDeleted, running.activity != nil, let end = running.end else { return }
        away = AwayState(start: end, since: moment, lastEntry: running, cause: cause)
    }

    /// Short Away Time after a lock or sleep resumes the last Time Entry; any other waits for the user's answer.
    private func userReturned(at moment: Date) {
        guard var away, away.returnedAt == nil else { return }
        let moment = max(moment, away.start)
        if !away.wasAsked, away.cause != .inactivity, moment.timeIntervalSince(away.start) < Double(shortAwayMinutes) * 60 {
            away.lastEntry.end = nil
            self.away = nil
            try? save()
            return
        }
        away.returnedAt = moment
        self.away = away
    }

    static func minute(of moment: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (moment.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }
}
