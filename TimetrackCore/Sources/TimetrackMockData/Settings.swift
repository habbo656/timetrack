import Foundation

// Settings of the Phase 1 prototype (ticket #13), with the defaults of spec #5. Target Hours, Days Off and
// the Overtime Balance start date are part of `MockDataSet`; shortcuts are stored by KeyboardShortcuts.

public struct MockSettings: Equatable, Sendable {
    /// What the menu bar shows next to the icon.
    public enum MenuBarDisplay: String, CaseIterable, Sendable {
        case iconOnly = "icon", runningDuration = "duration", todayTotal = "total"
    }

    public enum SummaryLanguage: CaseIterable, Sendable {
        case english, german
    }

    public static let roundingGrids = [1, 5, 6, 10, 15, 30, 60]

    /// Instruction to the language model, not UI text: the same in every UI language.
    public static let defaultSummaryPrompt = """
        Summarize the work done for one project on one day as two to four short bullet points. \
        Use only the activities listed, put the ones with the longest duration first, and do not mention durations.
        """

    public var menuBarDisplay = MenuBarDisplay.iconOnly
    public var launchesAtLogin = true
    public var inactivityMinutes = 10
    public var shortAwayMinutes = 5
    public var isReminderOn = true
    public var reminderDelayMinutes = 10
    public var reminderIntervalMinutes = 30
    public var roundingGridMinutes = 15
    public var showsWeekend = true
    public var summaryLanguage = SummaryLanguage.english
    public var summaryPrompt = MockSettings.defaultSummaryPrompt

    public init() {}
}

extension MockDataSet {
    /// Marks or clears the Day containing `moment` as a Day Off.
    public func settingDayOff(_ moment: Date, _ isDayOff: Bool) -> MockDataSet {
        let day = calendar.startOfDay(for: moment)
        var copy = self
        copy.daysOff.removeAll { $0 == day }
        if isDayOff { copy.daysOff = (copy.daysOff + [day]).sorted() }
        return copy
    }
}
