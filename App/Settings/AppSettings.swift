import TimetrackCore

/// The settings the app shows and changes, as stored in `ProjectBook`, which also defines their defaults. Target Hours, the
/// Overtime Balance, the Project Summaries' settings and the Export Template are not among them (`AppStore`);
/// shortcuts are stored by KeyboardShortcuts.
struct AppSettings: Equatable {
    /// What the menu bar shows next to the icon. The raw values are stored and used by `--menu-bar-display`.
    enum MenuBarDisplay: String, CaseIterable {
        case iconOnly = "icon", runningDuration = "duration", todayTotal = "total"
    }

    var menuBarDisplay: MenuBarDisplay
    var launchesAtLogin: Bool
    var inactivityMinutes: Int
    var shortAwayMinutes: Int
    var isReminderOn: Bool
    var reminderDelayMinutes: Int
    var reminderIntervalMinutes: Int
    var roundingGridMinutes: Int
    var showsWeekend: Bool
    var showsCalendarEvents: Bool
    var gapLimitMinutes: Int
    var tracksMeetings: Bool

    @MainActor
    init(_ book: ProjectBook) {
        // The core stores the display without knowing its values, so its default is here.
        menuBarDisplay = book.menuBarDisplay.flatMap(MenuBarDisplay.init) ?? .iconOnly
        launchesAtLogin = book.launchesAtLogin
        inactivityMinutes = book.inactivityMinutes
        shortAwayMinutes = book.shortAwayMinutes
        isReminderOn = book.isReminderOn
        reminderDelayMinutes = book.reminderDelayMinutes
        reminderIntervalMinutes = book.reminderIntervalMinutes
        roundingGridMinutes = book.roundingGridMinutes
        showsWeekend = book.showsWeekend
        showsCalendarEvents = book.showsCalendarEvents
        gapLimitMinutes = book.gapLimitMinutes
        tracksMeetings = book.tracksMeetings
    }
}
