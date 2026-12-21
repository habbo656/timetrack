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
    /// Asked before the Report edits tracked time; `false` refuses (an Away Time dialog is waiting for its answer).
    @ObservationIgnored var requestEdit: () -> Bool = { true }

    /// Projects and tracking, persistent.
    @ObservationIgnored let projectBook: ProjectBook

    init(data: MockDataSet, projectBook: ProjectBook) {
        self.projectBook = projectBook
        var data = data
        data.projects = Self.projects(in: projectBook)
        self.data = data
        settings = MockSettings()
        // The menu bar display is stored with the data (#16, docs/adr/0001); the other settings are still the prototype's.
        let saved = projectBook.menuBarDisplay.flatMap(MockSettings.MenuBarDisplay.init(rawValue:))
        if let display = LaunchOptions.menuBarDisplay ?? saved {
            settings.menuBarDisplay = display
        }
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
        data = data.startingActivity(description: description, projectID: projectID, at: LaunchOptions.now)
    }

    func stopTracking() {
        do {
            try projectBook.stopTracking()
        } catch {
            NSLog("Timetrack: cannot stop tracking: \(error)")
            return
        }
        data = data.stoppingTracking(at: LaunchOptions.now)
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
