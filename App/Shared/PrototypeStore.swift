import Foundation
import Observation
import TimetrackCore
import TimetrackMockData

/// The app's state, shared by the menu bar and all windows. Projects (#15), tracking (#16) and the Report's
/// Days and Weeks (#21) come from TimetrackCore's `ProjectBook`; Project Summaries, Target Hours and Days Off
/// are still mock data that lasts until the app quits. `data` holds a copy of the real Activities and Time Entries
/// for the Report's editors, which still apply the prototype's edit rules to it (until #24); `applyHistoryEdit`
/// stores their result in the core. The copy is renewed after each change to tracking or edit.
@MainActor
@Observable
final class PrototypeStore {
    var data: MockDataSet {
        didSet {
            refresh()
            onChange?()
        }
    }
    var settings: MockSettings {
        didSet {
            if settings.inactivityMinutes != oldValue.inactivityMinutes || settings.shortAwayMinutes != oldValue.shortAwayMinutes {
                do {
                    try projectBook.setInactivityMinutes(settings.inactivityMinutes)
                    try projectBook.setShortAwayMinutes(settings.shortAwayMinutes)
                } catch {
                    NSLog("Timetrack: cannot store the Away Time thresholds: \(error)")
                }
            }
            if settings.isReminderOn != oldValue.isReminderOn || settings.reminderDelayMinutes != oldValue.reminderDelayMinutes
                || settings.reminderIntervalMinutes != oldValue.reminderIntervalMinutes {
                do {
                    try projectBook.setReminderOn(settings.isReminderOn)
                    try projectBook.setReminderDelayMinutes(settings.reminderDelayMinutes)
                    try projectBook.setReminderIntervalMinutes(settings.reminderIntervalMinutes)
                } catch {
                    NSLog("Timetrack: cannot store the reminder settings: \(error)")
                }
                if settings.isReminderOn, !oldValue.isReminderOn { onReminderSwitchedOn?() }
            }
            if settings.launchesAtLogin != oldValue.launchesAtLogin {
                do {
                    try projectBook.setLaunchesAtLogin(settings.launchesAtLogin)
                } catch {
                    NSLog("Timetrack: cannot store launch at login: \(error)")
                }
                // Isolated runs never touch the system's login items.
                if !LaunchOptions.usesIsolatedStore { LoginItem.apply(settings.launchesAtLogin) }
            }
            if settings.showsWeekend != oldValue.showsWeekend {
                do {
                    try projectBook.setShowsWeekend(settings.showsWeekend)
                } catch {
                    NSLog("Timetrack: cannot store Show weekend: \(error)")
                }
            }
            if settings.roundingGridMinutes != oldValue.roundingGridMinutes {
                do {
                    try projectBook.setRoundingGridMinutes(settings.roundingGridMinutes)
                } catch {
                    NSLog("Timetrack: cannot store the rounding grid: \(error)")
                }
            }
            if settings.menuBarDisplay != oldValue.menuBarDisplay {
                do {
                    try projectBook.setMenuBarDisplay(settings.menuBarDisplay.rawValue)
                } catch {
                    NSLog("Timetrack: cannot store the menu bar display: \(error)")
                }
            }
            onChange?()
        }
    }
    /// The moment `data` last changed or the Report was brought back; an open Report shows the running
    /// Time Entry as of then.
    private(set) var refreshedAt = LaunchOptions.now

    @ObservationIgnored var onChange: (() -> Void)?
    /// The user switched the no-timer reminder on: the app asks for notification permission.
    @ObservationIgnored var onReminderSwitchedOn: (() -> Void)?
    /// Asked before the Report edits tracked time; `false` refuses (an Away Time dialog is waiting for its answer).
    @ObservationIgnored var requestEdit: () -> Bool = { true }

    /// Projects and tracking, persistent.
    @ObservationIgnored let projectBook: ProjectBook

    init(data: MockDataSet, projectBook: ProjectBook) {
        self.projectBook = projectBook
        var data = data
        data.projects = Self.projects(in: projectBook)
        Self.copyHistory(of: projectBook, into: &data)
        self.data = data
        var settings = MockSettings()
        // The menu bar display (#16), the Away Time thresholds (#18), launch at login (#19) and the reminder (#20)
        // and the Report's (#21) are stored with the data (docs/adr/0001); the other settings are still the prototype's.
        settings.showsWeekend = projectBook.showsWeekend
        settings.roundingGridMinutes = projectBook.roundingGridMinutes
        settings.launchesAtLogin = projectBook.launchesAtLogin
        settings.isReminderOn = projectBook.isReminderOn
        settings.reminderDelayMinutes = projectBook.reminderDelayMinutes
        settings.reminderIntervalMinutes = projectBook.reminderIntervalMinutes
        settings.inactivityMinutes = projectBook.inactivityMinutes
        settings.shortAwayMinutes = projectBook.shortAwayMinutes
        let saved = projectBook.menuBarDisplay.flatMap(MockSettings.MenuBarDisplay.init(rawValue:))
        if let display = LaunchOptions.menuBarDisplay ?? saved {
            settings.menuBarDisplay = display
        }
        // Assigned once, complete: each assignment after the first runs `didSet`, which would store the defaults
        // of the settings not loaded yet over the user's values.
        self.settings = settings
    }

    // MARK: Tracking

    /// Starts the Activity with this description and Project now, ending the running Time Entry.
    func start(description: String, projectID: MockProject.ID?) {
        let running = projectBook.runningTimeEntry?.id
        do {
            // Starting the running Activity again keeps its Time Entry running.
            guard try projectBook.start(description, project: projectID.flatMap(projectBook.project)).id != running else { return }
        } catch {
            NSLog("Timetrack: cannot start tracking: \(error)")
            return
        }
        syncHistory()
    }

    func stopTracking() {
        do {
            try projectBook.stopTracking()
        } catch {
            NSLog("Timetrack: cannot stop tracking: \(error)")
            return
        }
        syncHistory()
    }

    /// Stores the Activities and Time Entries of a Report edit (computed on `data` by the prototype's edit rules)
    /// in the core, then renews `data` from it.
    func applyHistoryEdit(_ edited: MockDataSet) {
        do {
            try projectBook.replaceHistory(
                activities: edited.activities.map { HistoryActivity(id: $0.id, description: $0.description, projectID: $0.projectID) },
                timeEntries: edited.timeEntries.map { HistoryTimeEntry(id: $0.id, activityID: $0.activityID, start: $0.start, end: $0.end) })
        } catch {
            NSLog("Timetrack: cannot store the edit: \(error)")
            return
        }
        syncHistory()
    }

    // MARK: Away Time

    /// Passes a system event (AwayMonitor) to the core.
    func handleSystemEvent(_ event: (ProjectBook) -> Void) {
        let before = historyFingerprint
        event(projectBook)
        if historyFingerprint != before { syncHistory() }
    }

    /// Resolves the pending Away Time in the core.
    func resolveAwayTime(_ assignment: AwayTimeAssignment, thenTracking: Bool) {
        guard projectBook.pendingAwayTime != nil else { return }
        do {
            try projectBook.resolveAwayTime(assignment, thenTracking: thenTracking)
        } catch {
            NSLog("Timetrack: cannot resolve the Away Time: \(error)")
            return
        }
        syncHistory()
    }

    /// Parses the Input Line against the real Projects, in the input line's terms.
    func parseInputLine(_ text: String) -> Result<InputLineCommand, InputLineError> {
        switch projectBook.parseInputLine(text) {
        case let .success(.start(description, project)): .success(.start(description: description, projectID: project?.id))
        case .success(.stop): .success(.stop)
        case .failure(.empty): .failure(.empty)
        case let .failure(.unknownProject(name)): .failure(.unknownProject(name))
        case .failure(.multipleProjects): .failure(.multipleProjects)
        case .failure(.missingDescription): .failure(.missingDescription)
        }
    }

    /// Input Line suggestions from the real Activity history.
    func suggestions(for text: String) -> [InputLineModel.Suggestion] {
        projectBook.suggestions(for: text).map { activity in
            InputLineModel.Suggestion(id: activity.id, description: activity.descriptionText,
                                      project: activity.project.flatMap { data.project($0.id) })
        }
    }

    func refresh() {
        refreshedAt = LaunchOptions.now
    }

    // MARK: Projects

    /// Why `name` cannot name the Project `id` (`nil`: a new Project).
    func projectNameError(_ name: String, for id: MockProject.ID?) -> ProjectError? {
        projectBook.nameError(name, for: id)
    }

    /// Whether real or mock Time Entries use the Project; then it cannot be deleted.
    func hasTimeEntries(projectID: MockProject.ID) -> Bool {
        data.hasTimeEntries(projectID: projectID) || projectBook.project(projectID).map(projectBook.hasTimeEntries) == true
    }

    /// Creates a Project (`id: nil`) or changes an existing one; returns its id.
    func saveProject(_ id: MockProject.ID?, name: String, description: String, colorHex: String) throws -> MockProject.ID {
        defer { syncProjects() }
        guard let id, let project = projectBook.project(id) else {
            return try projectBook.createProject(name: name, description: description, colorHex: colorHex).id
        }
        try projectBook.update(project, name: name, description: description, colorHex: colorHex)
        return id
    }

    func setProject(_ id: MockProject.ID, archived: Bool) throws {
        guard let project = projectBook.project(id) else { return }
        defer { syncProjects() }
        try archived ? projectBook.archive(project) : projectBook.unarchive(project)
    }

    /// Refused while real or mock Time Entries use the Project.
    func deleteProject(_ id: MockProject.ID) throws {
        guard let project = projectBook.project(id) else { return }
        if data.hasTimeEntries(projectID: id) { throw ProjectError.hasTimeEntries }
        defer { syncProjects() }
        try projectBook.delete(project)
        data = data.deletingProject(id)
    }

    /// A Time Entry's id and end (`nil` while running).
    private struct TimeEntryEnd: Equatable {
        let id: UUID
        let end: Date?
    }

    /// Changes when a Time Entry is added, removed or ends differently: then `data` needs renewing.
    private var historyFingerprint: [TimeEntryEnd] {
        projectBook.timeEntries.map { TimeEntryEnd(id: $0.id, end: $0.end) }
    }

    /// Renews the copy of the real Activities and Time Entries in `data`.
    func syncHistory() {
        var data = data
        Self.copyHistory(of: projectBook, into: &data)
        self.data = data
    }

    private static func copyHistory(of book: ProjectBook, into data: inout MockDataSet) {
        data.activities = book.activities.map(MockActivity.init)
        data.timeEntries = book.timeEntries.compactMap { entry in
            entry.activity.map { MockTimeEntry(id: entry.id, activityID: $0.id, start: entry.start, end: entry.end) }
        }
    }

    private func syncProjects() {
        data.projects = Self.projects(in: projectBook)
    }

    private static func projects(in book: ProjectBook) -> [MockProject] {
        book.projects.map {
            MockProject(id: $0.id, name: $0.name, description: $0.descriptionText, colorHex: $0.colorHex, isArchived: $0.isArchived)
        }
    }
}

extension MockActivity {
    /// The core's Activity in the prototype UI's terms, with the same id.
    init(_ activity: Activity) {
        self.init(id: activity.id, description: activity.descriptionText, projectID: activity.project?.id)
    }
}
