import Foundation
import Observation
import TimetrackCore
import TimetrackMockData

/// The app's state, shared by the menu bar and all windows. Projects (#15) and tracking (#16) come from
/// TimetrackCore's `ProjectBook`; the Report's history and Project Summaries are still mock data that lasts
/// until the app quits, until #21 replaces it. Starting and stopping are mirrored into the mock data so
/// the Report shows them meanwhile.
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
        self.data = data
        var settings = MockSettings()
        // The menu bar display (#16), the Away Time thresholds (#18), launch at login (#19) and the reminder (#20)
        // are stored with the data (docs/adr/0001); the other settings are still the prototype's.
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
        mockAwayStart = nil // starting by hand discards Away Time
        let running = projectBook.runningTimeEntry?.id
        do {
            // Starting the running Activity again keeps its Time Entry running.
            guard try projectBook.start(description, project: projectID.flatMap(projectBook.project)).id != running else { return }
        } catch {
            NSLog("Timetrack: cannot start tracking: \(error)")
            return
        }
        data = data.startingActivity(description: description, projectID: projectID, at: LaunchOptions.now)
    }

    func stopTracking() {
        mockAwayStart = nil
        do {
            try projectBook.stopTracking()
        } catch {
            NSLog("Timetrack: cannot stop tracking: \(error)")
            return
        }
        data = data.stoppingTracking(at: LaunchOptions.now)
    }

    // MARK: Away Time

    /// Where the mock running Time Entry stopped for Away Time, to resume it there.
    @ObservationIgnored private var mockAwayStart: Date?

    /// Passes a system event (AwayMonitor) to the core and mirrors its effect on tracking into the mock data.
    func handleSystemEvent(_ event: (ProjectBook) -> Void) {
        let before = projectBook.runningTimeEntry
        event(projectBook)
        let after = projectBook.runningTimeEntry
        if let before, after == nil, let end = before.end {
            mockAwayStart = end
            data = data.stoppingTracking(at: end)
        } else if before == nil, let after, let start = mockAwayStart {
            // Short Away Time: the stopped Time Entry runs on.
            mockAwayStart = nil
            if let index = data.timeEntries.lastIndex(where: { $0.end == start }) {
                data.timeEntries[index].end = nil
            } else if let activity = after.activity {
                data = data.startingActivity(description: activity.descriptionText, projectID: activity.project?.id, at: start)
            }
        }
    }

    /// Resolves the pending Away Time in the core and mirrors it into the mock data.
    func resolveAwayTime(_ assignment: AwayTimeAssignment, thenTracking: Bool) {
        guard let away = projectBook.pendingAwayTime else { return }
        let last = (description: away.lastActivity.descriptionText, projectID: away.lastActivity.project?.id)
        do {
            try projectBook.resolveAwayTime(assignment, thenTracking: thenTracking)
        } catch {
            NSLog("Timetrack: cannot resolve the Away Time: \(error)")
            return
        }
        mockAwayStart = nil
        guard let lastID = data.activities.first(where: { $0.description == last.description && $0.projectID == last.projectID })?.id
        else { return }
        let mockAssignment: MockAwayTimeAssignment = switch assignment {
        case .lastActivity: .lastActivity
        case let .activity(description, project): .activity(description: description, projectID: project?.id)
        case .discard: .discard
        }
        data = data.resolvingAwayTime(MockAwayTime(start: away.start, end: away.end, lastActivityID: lastID),
                                      assigningTo: mockAssignment, thenTracking: thenTracking)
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

    private func syncProjects() {
        data.projects = Self.projects(in: projectBook)
    }

    private static func projects(in book: ProjectBook) -> [MockProject] {
        book.projects.map {
            MockProject(id: $0.id, name: $0.name, description: $0.descriptionText, colorHex: $0.colorHex, isArchived: $0.isArchived)
        }
    }
}
