import Foundation
import SwiftData

/// The user's settings, one record in the store like all other data (docs/adr/0001). The global
/// shortcuts are stored by the app's KeyboardShortcuts package instead.
@Model
final class StoredSettings {
    /// How the menu bar shows tracking, as the app's raw value; `nil`: the default.
    var menuBarDisplay: String?
    /// `nil`: the default (AwayTime.swift), as for all settings here.
    var inactivityMinutes: Int?
    var shortAwayMinutes: Int?
    /// `nil`: not decided. Only versions that turned it on without asking left it like that for a user they had started for.
    var launchesAtLogin: Bool?
    /// The no-timer reminder (Reminder.swift).
    var isReminderOn: Bool?
    var reminderDelayMinutes: Int?
    var reminderIntervalMinutes: Int?
    /// The Report (Report.swift).
    var showsWeekend: Bool?
    var showsCalendarEvents: Bool?
    var roundingGridMinutes: Int?
    /// Filling gaps (GapFilling.swift).
    var gapLimitMinutes: Int?
    /// Target Hours in minutes, Monday first, valid before the first `StoredTargetHours` (WorkingHours.swift). Written only
    /// by versions in which Target Hours had no "valid from" date.
    var targetMinutes: [Int]?
    /// The Overtime Balance's first Day, as `Calendar.dayNumber`.
    var overtimeStartDay: Int?
    /// The Overtime Balance at the start of that Day; `nil`: 0, also for start dates stored before there was one.
    var openingBalanceMinutes: Int?
    /// Project Summaries (ProjectSummaries.swift): whether the language model writes them, `SummaryLanguage`'s raw value
    /// and the Summary Prompt.
    var summarizesWithModel: Bool?
    var summaryLanguage: String?
    var summaryPrompt: String?
    /// Which language model writes them (LanguageModelSource.swift): `LanguageModelSource`'s raw value, and for Ollama the
    /// address and the model's name.
    var languageModelSource: String?
    var ollamaAddress: String?
    var ollamaModel: String?
    /// The Markdown export (MarkdownExport.swift).
    var exportTemplate: String?
    /// Whether the introduction opened by itself.
    var wasIntroductionShown: Bool?
    /// Whether Teams meetings are tracked by themselves (Meetings.swift).
    var tracksMeetings: Bool?
    /// Whether the user connected the calendar (CalendarSync.swift).
    var isCalendarConnected: Bool?
    /// The calendars whose events are shown; `nil` until the user chooses.
    var calendarIDs: [String]?

    init() {}
}

extension ProjectBook {
    /// How the menu bar shows tracking, as the app last stored it; `nil` until then.
    public var menuBarDisplay: String? {
        storedSettings?.menuBarDisplay
    }

    public func setMenuBarDisplay(_ display: String) throws {
        settingsForChange.menuBarDisplay = display
        try save()
    }

    /// Whether the app starts at login; the app applies it to the system's login items. Off for a new user until they agree
    /// (#143). Earlier versions had it on by default, so it stays on for their users who never touched it.
    public var launchesAtLogin: Bool {
        storedSettings?.launchesAtLogin ?? !isIntroductionDue
    }

    public func setLaunchesAtLogin(_ launches: Bool) throws {
        settingsForChange.launchesAtLogin = launches
        try save()
    }

    /// Whether the introduction should open by itself: once, and only for a new user, who has neither Projects nor Time Entries.
    public var isIntroductionDue: Bool {
        storedSettings?.wasIntroductionShown != true && projects.isEmpty && firstTimeEntry == nil
    }

    /// The introduction opened; it does not open by itself again, even if the user skips it. Skipping its question about
    /// launching at login means no, so that is stored until the user agrees.
    public func introductionShown() throws {
        let launches = launchesAtLogin
        let settings = settingsForChange
        settings.launchesAtLogin = launches
        settings.wasIntroductionShown = true
        try save()
    }

    var storedSettings: StoredSettings? {
        fetch(FetchDescriptor<StoredSettings>()).first
    }

    /// The settings record, inserted on first change.
    var settingsForChange: StoredSettings {
        if let settings = storedSettings { return settings }
        let settings = StoredSettings()
        context.insert(settings)
        return settings
    }
}
