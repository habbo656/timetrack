import Foundation

/// The user's current stretch of activity with nothing running, and the last reminder shown in it.
struct ReminderState {
    /// The first input of the stretch; `nil` while tracking, away or inactive.
    var activeSince: Date?
    var lastShownAt: Date?
}

/// The no-timer reminder (spec #5, stories 26–27; ticket #20): after `reminderDelayMinutes` of user activity with
/// nothing running a reminder is due, then every `reminderIntervalMinutes` while that lasts. The app polls
/// `isNoTimerReminderDue` after each `userInputObserved` and reports a shown reminder with `noTimerReminderShown`.
/// Not persisted: a relaunch starts a new stretch.
extension ProjectBook {
    /// Whether the app should remind the user to track now.
    public var isNoTimerReminderDue: Bool {
        guard isReminderOn, runningTimeEntry == nil, away == nil, let since = reminder.activeSince else { return false }
        let now = clock()
        if let shown = reminder.lastShownAt {
            return now.timeIntervalSince(shown) >= Double(reminderIntervalMinutes) * 60
        }
        return now.timeIntervalSince(since) >= Double(reminderDelayMinutes) * 60
    }

    /// A screen lock or sleep: the user leaves, the stretch ends.
    func endStretchOfActivity() {
        reminder = ReminderState()
    }

    /// The app showed the reminder now; the next one is due an interval later.
    public func noTimerReminderShown() {
        reminder.lastShownAt = clock()
    }

    /// Called with every polled input (`userInputObserved`). Idle for the inactivity threshold, the user counts as
    /// away, as for tracking: the stretch ends and the next input starts a new one.
    func observeActivityForReminder(lastInputAt lastInput: Date) {
        let isInactive = clock().timeIntervalSince(lastInput) >= Double(inactivityMinutes) * 60
        if runningTimeEntry != nil || away != nil || isInactive {
            reminder = ReminderState()
        } else if reminder.activeSince == nil {
            reminder.activeSince = lastInput
        }
    }

    // MARK: Settings

    /// Whether the reminder is switched on (default on).
    public var isReminderOn: Bool {
        storedSettings?.isReminderOn ?? true
    }

    public func setReminderOn(_ isOn: Bool) throws {
        settingsForChange.isReminderOn = isOn
        try save()
    }

    /// Minutes of activity with nothing running before the first reminder (default 10).
    public var reminderDelayMinutes: Int {
        storedSettings?.reminderDelayMinutes ?? 10
    }

    public func setReminderDelayMinutes(_ minutes: Int) throws {
        settingsForChange.reminderDelayMinutes = max(minutes, 1)
        try save()
    }

    /// Minutes between repeated reminders (default 30).
    public var reminderIntervalMinutes: Int {
        storedSettings?.reminderIntervalMinutes ?? 30
    }

    public func setReminderIntervalMinutes(_ minutes: Int) throws {
        settingsForChange.reminderIntervalMinutes = max(minutes, 1)
        try save()
    }
}
