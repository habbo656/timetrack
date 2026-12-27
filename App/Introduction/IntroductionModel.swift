import Observation
import TimetrackCore
import TimetrackMockData

/// State of one run of the introduction (#81): the step shown and the Projects created in it.
@MainActor
@Observable
final class IntroductionModel {
    enum Step: String, CaseIterable {
        case welcome, projects, start, tips
    }

    enum Notifications { case notAsked, allowed, denied }

    let store: PrototypeStore
    private(set) var step: Step = .welcome
    /// Only Projects created in this run can be removed here; older ones belong to the Projects window.
    private(set) var createdProjects: Set<MockProject.ID> = []
    /// Set to the system's state when a run begins.
    var notifications: Notifications = .notAsked

    @ObservationIgnored let openInputLine: () -> Void
    @ObservationIgnored private let requestNotifications: () async -> Bool
    @ObservationIgnored private let close: () -> Void

    /// `requestNotifications` asks for permission and returns whether the user gave it.
    init(store: PrototypeStore, openInputLine: @escaping () -> Void, requestNotifications: @escaping () async -> Bool,
         close: @escaping () -> Void) {
        self.store = store
        self.openInputLine = openInputLine
        self.requestNotifications = requestNotifications
        self.close = close
    }

    /// Begins a new run.
    func restart(at step: Step = .welcome) {
        self.step = step
        createdProjects = []
        notifications = .notAsked
    }

    var isFirst: Bool { step == Step.allCases.first }
    var isLast: Bool { step == Step.allCases.last }

    func next() { isLast ? close() : move(by: 1) }
    func back() { move(by: -1) }
    func skip() { close() }

    private func move(by offset: Int) {
        let steps = Step.allCases
        guard let index = steps.firstIndex(of: step), steps.indices.contains(index + offset) else { return }
        step = steps[index + offset]
    }

    // MARK: Projects

    var projects: [MockProject] { store.data.projects.filter { !$0.isArchived } }

    func createProject(named name: String) throws {
        let id = try store.saveProject(nil, name: name, description: "", colorHex: ProjectPalette.next(in: store.data.projects))
        createdProjects.insert(id)
    }

    func canRemove(_ project: MockProject) -> Bool {
        createdProjects.contains(project.id) && !store.hasTimeEntries(projectID: project.id)
    }

    func remove(_ project: MockProject) throws {
        try store.deleteProject(project.id)
        createdProjects.remove(project.id)
    }

    // MARK: Tracking

    /// The running Activity as typed in the Input Line, e.g. "Fix login @Acme"; `nil` while nothing is tracked.
    var runningActivity: String? {
        _ = store.historyRevision // `ProjectBook` is not observable
        guard let activity = store.projectBook.runningTimeEntry?.activity else { return nil }
        return [activity.descriptionText, activity.project.map { "@\($0.name)" }].compactMap { $0 }.joined(separator: " ")
    }

    // MARK: Notifications

    func askForNotifications() {
        Task { notifications = await requestNotifications() ? .allowed : .denied }
    }
}
