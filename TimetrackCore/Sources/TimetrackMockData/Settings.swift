import Foundation

// Settings of the Phase 1 prototype (ticket #13), with the defaults of spec #5. Target Hours, Days Off,
// the Overtime Balance start date and the Project Summaries' settings are TimetrackCore's; shortcuts are stored by KeyboardShortcuts.

public struct MockSettings: Equatable, Sendable {
    /// What the menu bar shows next to the icon.
    public enum MenuBarDisplay: String, CaseIterable, Sendable {
        case iconOnly = "icon", runningDuration = "duration", todayTotal = "total"
    }

    public var menuBarDisplay = MenuBarDisplay.iconOnly
    public var launchesAtLogin = true
    public var inactivityMinutes = 10
    public var shortAwayMinutes = 5
    public var isReminderOn = true
    public var reminderDelayMinutes = 10
    public var reminderIntervalMinutes = 30
    public var roundingGridMinutes = 15
    public var showsWeekend = true
    public var gapLimitMinutes = 15

    public init() {}
}
