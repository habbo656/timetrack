import Foundation
import Observation
import TimetrackCore
import TimetrackMockData

/// The app's state, shared by the menu bar and all windows. Projects come from TimetrackCore's
/// `ProjectBook` (#15); Activities, Time Entries and Project Summaries are still mock data that lasts
/// until the app quits, until #16 and #21 replace them.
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
        didSet { onChange?() }
    }
    /// The moment `data` last changed or the Report was brought back; an open Report shows the running
    /// Time Entry as of then.
    private(set) var refreshedAt = LaunchOptions.now

    @ObservationIgnored var onChange: (() -> Void)?
    /// Asked before the Report edits tracked time; `false` refuses (an Away Time dialog is waiting for its answer).
    @ObservationIgnored var requestEdit: () -> Bool = { true }

    @ObservationIgnored private let projectBook: ProjectBook

    init(data: MockDataSet, projectBook: ProjectBook) {
        self.projectBook = projectBook
        var data = data
        data.projects = Self.projects(in: projectBook)
        self.data = data
        settings = MockSettings()
        if let display = LaunchOptions.menuBarDisplay { settings.menuBarDisplay = display }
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
