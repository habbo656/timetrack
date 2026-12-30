import Foundation
import SwiftData

/// A call that uses the microphone, from the first to the last time the app saw it.
struct CallState {
    /// What continues after the meeting.
    struct Previous {
        /// The Time Entry the meeting interrupted, if it is still there.
        var entryID: UUID?
        let description: String
        let projectID: UUID?
    }

    let since: Date
    /// Set when the call has ended but that could not be saved yet.
    var endedAt: Date?
    /// The meeting's Time Entry, once the call has lasted long enough.
    var entryID: UUID?
    var previous: Previous?
    /// The user started or stopped tracking by hand during the call: the rest is not tracked automatically.
    var isOverridden = false
    /// The running Time Entry was booked during the call (Booking.swift): it goes on instead, unless the booking is removed.
    var isBooked = false
}

/// Tracking meetings by themselves (ticket #46). The app polls whether a call uses the microphone and passes it to
/// `callObserved`; a call of `minimumCallDuration` becomes a Time Entry from its beginning, and what ran before continues
/// after it. The user counts as present during a call: neither missing input nor a screen lock ends tracking then.
/// Not persisted: a quit during a meeting is recovered at the next launch like any other (AppLaunch.swift).
extension ProjectBook {
    /// Shorter calls, such as a cancelled preview before joining, change nothing.
    static let minimumCallDuration: TimeInterval = 30

    /// Whether a call uses the microphone right now. `placeholder` describes the meeting's Activity until the user names it.
    public func callObserved(isActive: Bool, placeholder: String) {
        let now = clock()
        guard isActive else {
            if isInCall {
                call?.endedAt = now
                lastInCallAt = now
            }
            finishCall()
            return
        }
        // An earlier one that could not be saved.
        finishCall()
        if call == nil {
            call = CallState(since: now)
            // Nothing interrupts a booked Time Entry, which may well be this meeting.
            call?.isBooked = bookedUntil != nil
        }
        guard isInCall, let call else { return }
        lastInCallAt = now
        guard call.entryID == nil, !call.isOverridden, !call.isBooked, now.timeIntervalSince(call.since) >= Self.minimumCallDuration else { return }
        // Tried again at the next poll when saving fails.
        saveCall("the start of a meeting") { try startMeeting(since: call.since, placeholder: placeholder) }
    }

    var isInCall: Bool { call != nil && call?.endedAt == nil }

    /// The Mac goes to sleep, which cuts a call off. One that still uses the microphone after waking is a new one.
    func endCallForSleep() {
        guard isInCall else { return }
        call?.endedAt = clock()
        finishCall()
    }

    private func startMeeting(since: Date, placeholder: String) throws {
        var start = Self.minute(of: since)
        // Whoever takes a call is back.
        userReturned(at: start)
        if let returnedAt = away?.returnedAt { start = max(start, returnedAt) }
        // An earlier one, whose Time Entry was deleted, is not for the meeting.
        deleteBooking()
        let running = runningTimeEntry
        if let running {
            start = max(start, running.start)
        } else if let lastEnd = historyIndex.entries.values.compactMap(\.end).max() {
            // Stopped by hand just after the call began.
            start = max(start, lastEnd)
        }
        guard start <= currentMinute else { return }
        if let running {
            if let activity = running.activity {
                call?.previous = .init(entryID: running.id, description: activity.descriptionText, projectID: activity.project?.id)
            }
            // Without any length it is not reported as discarded, since it goes on after the meeting.
            if running.start == start { remove(running) } else { running.end = start }
        }
        let entry = TimeEntry(activity: findOrInsertActivity(description: placeholder, project: nil), start: start)
        context.insert(entry)
        call?.entryID = entry.id
        away?.meetings.insert(entry.id)
        reminder = ReminderState()
        try save()
    }

    /// Ends the meeting of a call that has ended. When saving fails, the next poll tries again, with the same end.
    private func finishCall() {
        guard let call, let endedAt = call.endedAt else { return }
        guard saveCall("the end of a meeting", { try endMeeting(of: call, at: endedAt) }) else { return }
        // The user left during the call.
        if isAsleep || isScreenLocked { leave(at: endedAt, cause: isAsleep ? .sleep : .lock) }
        // A booked one still runs.
        if let entry = call.entryID.flatMap(timeEntry), entry.end != nil || call.isBooked { onMeetingEnded?(entry) }
    }

    private func endMeeting(of call: CallState, at endedAt: Date) throws {
        // Nothing runs when the user has deleted the running meeting in the Report.
        if call.entryID != nil, !call.isOverridden, !call.isBooked, let running = runningTimeEntry {
            let end = max(Self.minute(of: endedAt), running.start)
            endRunningTimeEntry(at: end)
            if let previous = call.previous { resume(previous, at: end) }
        }
        self.call = nil
        try save()
    }

    /// The user answered the question about Away Time during or after a meeting: this Activity goes on after it. Does not save.
    func continueAfterMeetings(_ activity: Activity, lastEnd: Date?) {
        if let entryID = call?.entryID, call?.isOverridden == false, runningTimeEntry?.id == entryID {
            call?.previous = .init(entryID: nil, description: activity.descriptionText, projectID: activity.project?.id)
        } else if runningTimeEntry == nil, let lastEnd {
            context.insert(TimeEntry(activity: activity, start: lastEnd))
        }
    }

    /// Does not save.
    private func resume(_ previous: CallState.Previous, at moment: Date) {
        let entry = previous.entryID.flatMap(timeEntry)
        if let entry, entry.end == moment {
            // The meeting was discarded for having no length.
            entry.end = nil
            return
        }
        // The user may have renamed it during the meeting.
        let activity = entry?.activity
            ?? findOrInsertActivity(description: previous.description, project: previous.projectID.flatMap(project))
        context.insert(TimeEntry(activity: activity, start: moment))
    }

    // MARK: Settings

    /// Whether the app watches for meetings (default off).
    public var tracksMeetings: Bool {
        storedSettings?.tracksMeetings ?? false
    }

    public func setTracksMeetings(_ tracks: Bool) throws {
        settingsForChange.tracksMeetings = tracks
        try save()
    }

    @discardableResult
    private func saveCall(_ purpose: String, _ change: () throws -> Void) -> Bool {
        do {
            try restoringStateOnFailure(change)
            return true
        } catch {
            NSLog("Timetrack: cannot store \(purpose): \(error)")
            return false
        }
    }
}
