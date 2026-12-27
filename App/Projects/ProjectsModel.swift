import AppKit
import Observation
import TimetrackCore
import TimetrackMockData

/// State of the Projects window: the selected Project and its form. Asks before the form's unsaved changes are lost.
@MainActor
@Observable
final class ProjectsModel {
    enum Selection: Hashable {
        case project(MockProject.ID)
        case new
    }

    let store: PrototypeStore
    /// The row selected in the list. While the user is asked about unsaved changes, the form still shows the row before.
    var selection: Selection? {
        didSet { if selection != shown { leaveForm() } }
    }
    /// What the form shows.
    private(set) var shown: Selection?
    private(set) var form: ProjectFormModel?
    /// The window that shows the question.
    @ObservationIgnored private let window: () -> NSWindow?
    /// Tests answer the question here instead of in a sheet.
    @ObservationIgnored var answerForTests: UnsavedChanges.Answer?

    init(store: PrototypeStore, window: @escaping () -> NSWindow?) {
        self.store = store
        self.window = window
        show(launchSelection ?? projects(archived: false).first.map { .project($0.id) })
    }

    func projects(archived: Bool) -> [MockProject] {
        store.data.projects
            .filter { $0.isArchived == archived }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// `--project new|<name>` pre-selects, for the `projects` snapshot.
    private var launchSelection: Selection? {
        guard let name = LaunchOptions.project else { return nil }
        return name == "new" ? .new : store.data.projects.first { $0.name == name }.map { .project($0.id) }
    }

    /// Returns whether the form was saved; a new Project is then selected.
    @discardableResult
    func save() -> Bool {
        guard let form else { return true }
        guard let id = form.save() else { return false }
        if shown == .new { show(.project(id)) }
        return true
    }

    var hasUnsavedChanges: Bool { form?.hasUnsavedChanges == true }

    /// Whether the window may close now; with unsaved changes it closes after the answer.
    func mayClose() -> Bool {
        guard hasUnsavedChanges else { return true }
        ask { [weak self] in
            guard let self else { return }
            show(shown)
            window()?.close()
        }
        return false
    }

    /// Whether the app may quit; asks about unsaved changes and waits for the answer.
    func mayQuit() -> Bool {
        guard let form, form.hasUnsavedChanges else { return true }
        return resolve(UnsavedChanges.answer(alert(for: form).runModal()))
    }

    private func show(_ selection: Selection?) {
        shown = selection
        form = switch selection {
        case let .project(id): ProjectFormModel(store: store, projectID: id)
        case .new: ProjectFormModel(store: store, projectID: nil)
        case nil: nil
        }
        self.selection = selection
    }

    private func leaveForm() {
        let target = selection
        guard hasUnsavedChanges else { return show(target) }
        ask { [weak self] in self?.show(target) }
    }

    /// Goes on once the changes are saved or discarded; otherwise the form stays.
    private func ask(then proceed: @escaping () -> Void) {
        if let answerForTests { return finish(answerForTests, then: proceed) }
        guard let form, let window = window() else { return }
        alert(for: form).beginSheetModal(for: window) { [weak self] response in
            self?.finish(UnsavedChanges.answer(response), then: proceed)
        }
    }

    private func finish(_ answer: UnsavedChanges.Answer, then proceed: () -> Void) {
        if resolve(answer) { proceed() } else { selection = shown }
    }

    /// `false`: the user cancelled, or saving was refused and the form tells why.
    private func resolve(_ answer: UnsavedChanges.Answer) -> Bool {
        switch answer {
        case .save: save()
        case .discard: true
        case .cancel: false
        }
    }

    private func alert(for form: ProjectFormModel) -> NSAlert {
        let message = if let project = form.project {
            String(localized: "Save the changes to “\(project.name)”?", comment: "Question before unsaved changes to a Project are lost")
        } else {
            String(localized: "Save the new Project?", comment: "Question before a new, unsaved Project is lost")
        }
        return UnsavedChanges.alert(message, info: String(localized: "Otherwise your changes will be lost."))
    }
}

/// The form of one Project: its name, description and colour until they are saved.
@MainActor
@Observable
final class ProjectFormModel: Identifiable {
    let store: PrototypeStore
    /// `nil` creates a Project.
    let projectID: MockProject.ID?
    var name: String {
        didSet { if name != oldValue { commandNotice = nil } }
    }
    var description: String
    var colorHex: String
    /// A refusal from the last archive, unarchive, delete or save.
    private(set) var commandNotice: String?
    /// The colour proposed for a new Project.
    private let initialColorHex: String

    init(store: PrototypeStore, projectID: MockProject.ID?) {
        self.store = store
        self.projectID = projectID
        let project = projectID.flatMap(store.data.project)
        name = project?.name ?? ""
        description = project?.description ?? ""
        initialColorHex = project?.colorHex ?? ProjectPalette.next(in: store.data.projects)
        colorHex = initialColorHex
    }

    /// As stored; `nil` for a new or deleted one.
    var project: MockProject? { projectID.flatMap(store.data.project) }
    var isDeleted: Bool { projectID != nil && project == nil }

    var nameError: ProjectError? { store.projectNameError(name, for: projectID) }

    var hasUnsavedChanges: Bool {
        if isDeleted { return false }
        return name != project?.name ?? "" || description != project?.description ?? "" || colorHex != project?.colorHex ?? initialColorHex
    }

    /// Runs a Project command and shows its refusal, if any.
    func perform(_ command: () throws -> Void) {
        do {
            try command()
            commandNotice = nil
        } catch {
            commandNotice = (error as? ProjectError)?.notice
                ?? String(localized: "The change could not be saved.", comment: "Project notice")
        }
    }

    /// Returns the saved Project's id; `nil` when it was refused.
    func save() -> MockProject.ID? {
        if let nameError {
            // The others already show below the name.
            commandNotice = nameError == .emptyName ? nameError.notice : nil
            return nil
        }
        var saved: MockProject.ID?
        perform {
            let id = try store.saveProject(projectID, name: name, description: description, colorHex: colorHex)
            // Show what was stored (without "@" and surrounding spaces).
            name = store.data.project(id)?.name ?? name
            description = store.data.project(id)?.description ?? ""
            saved = id
        }
        return saved
    }
}
