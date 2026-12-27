import AppKit
import Observation
import TimetrackCore
import TimetrackMockData

/// The app's state, shared by the menu bar and all windows. Projects (#15), tracking (#16), the Report (#21), its
/// editing (#24), working hours (#22) and Project Summaries (#25) come from TimetrackCore's `ProjectBook`. `data` holds a
/// copy of the Projects, but no Activities, Time Entries, Days Off or Project Summaries.
@MainActor
@Observable
final class PrototypeStore {
    var data: MockDataSet {
        didSet {
            refresh()
            onChange?()
        }
    }
    /// After a failure to store one, they show the stored values again.
    var settings: MockSettings {
        didSet {
            guard !isRestoringSettings else { return }
            attempt(saveSettingMessage) { try storeSettings(changedFrom: oldValue) } onFailure: { settings = Self.storedSettings(in: projectBook) }
            onChange?()
        }
    }
    /// Whether the language model writes the Project Summaries; changed through the Summarizer, since it may be waiting for it.
    var summarizesWithModel: Bool {
        didSet {
            guard !isRestoringSettings else { return }
            attempt(saveSettingMessage) { try summarizer.setSummarizesWithModel(summarizesWithModel) }
                onFailure: { summarizesWithModel = projectBook.summarizesWithModel }
        }
    }
    /// The Project Summaries' language and Summary Prompt. Changing them leaves existing summaries as they are.
    var summaryLanguage: SummaryLanguage {
        didSet {
            guard !isRestoringSettings else { return }
            attempt(saveSettingMessage) { try projectBook.setSummaryLanguage(summaryLanguage) }
                onFailure: { summaryLanguage = projectBook.summaryLanguage }
            // The default Export Template follows the language.
            exportTemplate = projectBook.exportTemplate
        }
    }
    var summaryPrompt: String {
        didSet {
            guard !isRestoringSettings else { return }
            attempt(saveSettingMessage) { try projectBook.setSummaryPrompt(summaryPrompt) }
                onFailure: { summaryPrompt = projectBook.summaryPrompt }
        }
    }
    /// How "Copy" writes the Report.
    var exportTemplate: String {
        didSet {
            guard !isRestoringSettings else { return }
            attempt(saveSettingMessage) { try projectBook.setExportTemplate(exportTemplate) }
                onFailure: { exportTemplate = projectBook.exportTemplate }
        }
    }
    /// A setting gets its stored value back, which must not be stored again.
    @ObservationIgnored private var isRestoringSettings = false
    /// Counts the changes to the real Activities, Time Entries, working hours and Project Summaries: `ProjectBook` is not observable, so
    /// views that show them read this to be updated.
    private(set) var historyRevision = 0
    /// The moment `data` or the history last changed or the Report was brought back; an open Report shows the running
    /// Time Entry as of then.
    private(set) var refreshedAt = LaunchOptions.now

    /// Counts the requests to show today in the open Report (a click on the "Today" widget).
    private(set) var todayRequests = 0
    func showTodayInReport() { todayRequests += 1 }

    @ObservationIgnored var onChange: (() -> Void)?
    /// A change was not saved: the app shows this message.
    @ObservationIgnored var onSaveFailure: ((_ message: String) -> Void)?
    /// The user switched the no-timer reminder on: the app asks for notification permission.
    @ObservationIgnored var onReminderSwitchedOn: (() -> Void)?
    /// Asked before the Report edits tracked time; `false` refuses (an Away Time dialog is waiting for its answer).
    @ObservationIgnored var requestEdit: () -> Bool = { true }

    /// The Report window's undo (⌘Z). It lives as long as the app, so closing the Report keeps it.
    @ObservationIgnored let undoManager = UndoManager()

    /// Projects and tracking, persistent.
    @ObservationIgnored let projectBook: ProjectBook
    /// Generates Project Summaries; observable itself.
    @ObservationIgnored let summarizer: Summarizer

    init(data: MockDataSet, projectBook: ProjectBook, summaryGenerator: any SummaryGenerator) {
        self.projectBook = projectBook
        summarizer = Summarizer(book: projectBook, generator: summaryGenerator)
        if let usesModel = LaunchOptions.summarizesWithModel { try? summarizer.setSummarizesWithModel(usesModel) }
        summarizesWithModel = projectBook.summarizesWithModel
        summaryLanguage = projectBook.summaryLanguage
        summaryPrompt = projectBook.summaryPrompt
        if let template = LaunchOptions.exportTemplate { try? projectBook.setExportTemplate(template) }
        exportTemplate = projectBook.exportTemplate
        var data = data
        data.projects = Self.projects(in: projectBook)
        data.activities = []
        data.timeEntries = []
        data.daysOff = []
        data.projectSummaries = []
        self.data = data
        var settings = Self.storedSettings(in: projectBook)
        if let display = LaunchOptions.menuBarDisplay { settings.menuBarDisplay = display }
        // Assigned once, complete: each assignment after the first runs `didSet`, which would store the defaults
        // of the settings not loaded yet over the user's values.
        self.settings = settings
        summarizer.onChange = { [weak self] in self?.historyChanged() }
    }

    // MARK: Saving

    /// Runs a change that saves. When it fails, the user reads `message` and `onFailure` runs; returns whether it succeeded.
    @discardableResult
    func attempt(_ message: String = String(localized: "The change could not be saved."), _ change: () throws -> Void,
                 onFailure: () -> Void = {}) -> Bool {
        do {
            try change()
            return true
        } catch {
            NSLog("Timetrack: \(message) \(error)")
            isRestoringSettings = true
            onFailure()
            isRestoringSettings = false
            onSaveFailure?(message)
            return false
        }
    }

    private var saveSettingMessage: String {
        String(localized: "The setting could not be saved.", comment: "Hint after saving failed")
    }

    /// The settings stored with the data (docs/adr/0001).
    private static func storedSettings(in book: ProjectBook) -> MockSettings {
        var settings = MockSettings()
        settings.showsWeekend = book.showsWeekend
        settings.roundingGridMinutes = book.roundingGridMinutes
        settings.gapLimitMinutes = book.gapLimitMinutes
        settings.launchesAtLogin = book.launchesAtLogin
        settings.isReminderOn = book.isReminderOn
        settings.reminderDelayMinutes = book.reminderDelayMinutes
        settings.reminderIntervalMinutes = book.reminderIntervalMinutes
        settings.inactivityMinutes = book.inactivityMinutes
        settings.shortAwayMinutes = book.shortAwayMinutes
        if let display = book.menuBarDisplay.flatMap(MockSettings.MenuBarDisplay.init(rawValue:)) { settings.menuBarDisplay = display }
        return settings
    }

    /// Stores what changed and applies it to the system.
    private func storeSettings(changedFrom old: MockSettings) throws {
        func store<Value: Equatable>(_ setting: KeyPath<MockSettings, Value>, _ set: (Value) throws -> Void) throws {
            if settings[keyPath: setting] != old[keyPath: setting] { try set(settings[keyPath: setting]) }
        }
        try store(\.inactivityMinutes, projectBook.setInactivityMinutes)
        try store(\.shortAwayMinutes, projectBook.setShortAwayMinutes)
        try store(\.reminderDelayMinutes, projectBook.setReminderDelayMinutes)
        try store(\.reminderIntervalMinutes, projectBook.setReminderIntervalMinutes)
        try store(\.isReminderOn) { isOn in
            try projectBook.setReminderOn(isOn)
            if isOn { onReminderSwitchedOn?() }
        }
        try store(\.showsWeekend, projectBook.setShowsWeekend)
        try store(\.roundingGridMinutes, projectBook.setRoundingGridMinutes)
        try store(\.gapLimitMinutes, projectBook.setGapLimitMinutes)
        try store(\.menuBarDisplay) { try projectBook.setMenuBarDisplay($0.rawValue) }
        try store(\.launchesAtLogin) { launches in
            try projectBook.setLaunchesAtLogin(launches)
            // Isolated runs never touch the system's login items.
            if !LaunchOptions.usesIsolatedStore { LoginItem.apply(launches) }
        }
    }

    // MARK: Tracking

    /// Starts the Activity with this description and Project now, ending the running Time Entry.
    func start(description: String, projectID: MockProject.ID?) {
        let running = projectBook.runningTimeEntry?.id
        var started: UUID?
        attempt(String(localized: "Tracking was not started: the change could not be saved.", comment: "Hint after saving failed")) {
            started = try projectBook.start(description, project: projectID.flatMap(projectBook.project)).id
        }
        // Starting the running Activity again keeps its Time Entry running.
        if let started, started != running { historyChanged() }
    }

    func stopTracking() {
        let message = String(localized: "Tracking was not stopped: the change could not be saved.", comment: "Hint after saving failed")
        if attempt(message, projectBook.stopTracking) { historyChanged() }
    }

    // MARK: Editing in the Report

    /// Runs an edit of Activities, Time Entries or Project Summaries on the core; a refused one throws and changes nothing.
    /// ⌘Z in the Report takes it back, named `undoName` in the Edit menu; `nil` for edits of Project Summaries, which
    /// cannot be undone.
    func editHistory(undoName: String?, _ edit: (ProjectBook) throws -> Void) throws {
        if let undoName {
            if let undo = try projectBook.recordingUndo(of: { try edit(projectBook) }) { registerUndo(undo, name: undoName) }
        } else {
            try edit(projectBook)
        }
        historyChanged()
    }

    private func registerUndo(_ undo: EditUndo, name: String) {
        undoManager.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated { store.undoEdit(undo, name: name) }
        }
        undoManager.setActionName(name)
    }

    private func undoEdit(_ undo: EditUndo, name: String) {
        guard requestEdit() else {
            // Refused for now, so it stays available. Registered later: during an undo it would become a redo.
            Task { registerUndo(undo, name: name) }
            return
        }
        do {
            try projectBook.undo(undo)
            historyChanged()
        } catch is EditUndoError {
            NSLog("Timetrack: cannot undo “\(name)”: changed since")
            NSSound.beep()
        } catch {
            attempt { throw error }
            // Stays available, as above.
            Task { registerUndo(undo, name: name) }
        }
    }

    /// What filling the gaps of these Days would change.
    func gapFills(days: [Date]) -> [GapFill] {
        _ = historyRevision
        _ = settings.gapLimitMinutes
        return projectBook.gapFills(days: days, calendar: data.calendar)
    }

    /// Fills the gaps of these Days; ⌘Z in the Report takes it back in one step.
    func fillGaps(days: [Date]) throws {
        try editHistory(undoName: String(localized: "Fill Gaps", comment: "Undo menu item's action, and title of the preview")) { book in
            try book.fillGaps(days: days, calendar: data.calendar)
        }
    }

    /// The Time Entries directly before and after this one, which it can be merged with.
    func adjacentTimeEntries(to id: MockTimeEntry.ID) -> [MockTimeEntry] {
        _ = historyRevision
        guard let entry = projectBook.timeEntry(id) else { return [] }
        let (previous, next) = projectBook.adjacentTimeEntries(to: entry)
        return [previous, next].compactMap { $0.flatMap(MockTimeEntry.init) }
    }

    /// The nearest Time Entries on the same Day before and after a stored one.
    func nearestTimeEntries(to id: MockTimeEntry.ID) -> (previous: MockTimeEntry?, next: MockTimeEntry?) {
        _ = historyRevision
        guard let entry = projectBook.timeEntry(id) else { return (nil, nil) }
        return Self.values(projectBook.nearestTimeEntries(to: entry, calendar: data.calendar))
    }

    /// The same for a new Time Entry offered at `interval`.
    func nearestTimeEntries(to interval: DateInterval) -> (previous: MockTimeEntry?, next: MockTimeEntry?) {
        _ = historyRevision
        return Self.values(projectBook.nearestTimeEntries(to: interval, calendar: data.calendar))
    }

    private static func values(_ neighbours: (previous: TimeEntry?, next: TimeEntry?)) -> (previous: MockTimeEntry?, next: MockTimeEntry?) {
        (neighbours.previous.flatMap(MockTimeEntry.init), neighbours.next.flatMap(MockTimeEntry.init))
    }

    /// The Activity's description for menus and questions; empty when it is gone.
    func activityDescription(_ id: MockActivity.ID) -> String {
        _ = historyRevision
        return projectBook.activity(id)?.descriptionText ?? ""
    }

    /// Parses an Activity typed in an editor; `keeping` stays valid as `@Name` although archived.
    func parseActivity(_ text: String, keeping projectID: MockProject.ID?) -> Result<ParsedActivity, InputLineError> {
        // `ProjectBook` is not observable: reading the Projects updates an open editor when they change.
        _ = data.projects
        return projectBook.parseActivity(text, keeping: projectID.flatMap(projectBook.project)).mapError(InputLineError.init)
    }

    // MARK: Project Summaries

    /// The Project Summaries being edited. They live as long as the app, so neither another period nor closing the Report
    /// loses one; "Save" and "Cancel" end them.
    private(set) var summaryDrafts: [ProjectGroup.ID: SummaryDraft] = [:]

    var hasUnsavedSummaries: Bool { summaryDrafts.values.contains { $0.isChanged } }

    /// Project and Day of each unsaved one, for the question before quitting; a draft's card may be out of sight.
    var unsavedSummaryNames: [String] {
        summaryDrafts.filter(\.value.isChanged).keys.sorted { $0.day < $1.day }.map { id in
            let project = Format.projectName(id.projectID.flatMap(data.project))
            return "\(project), \(id.day.formatted(date: .abbreviated, time: .omitted))"
        }
    }

    func editSummary(_ id: ProjectGroup.ID, text: String) {
        summaryDrafts[id] = SummaryDraft(text: text)
    }

    func discardSummaryDraft(_ id: ProjectGroup.ID) {
        summaryDrafts[id] = nil
    }

    /// Returns whether it was saved; otherwise the draft stays.
    @discardableResult
    func saveSummaryDraft(_ id: ProjectGroup.ID) -> Bool {
        guard let draft = summaryDrafts[id] else { return true }
        // Unchanged, it must not replace a Project Summary generated since.
        let isSaved = !draft.isChanged || attempt {
            try editHistory(undoName: nil) { book in
                try book.setProjectSummary(draft.text, day: id.day, project: id.projectID.flatMap(book.project), calendar: data.calendar)
            }
        }
        if isSaved { summaryDrafts[id] = nil }
        return isSaved
    }

    /// Returns whether all were saved.
    func saveSummaryDrafts() -> Bool {
        summaryDrafts.keys.allSatisfy { saveSummaryDraft($0) }
    }

    /// Fills the missing and outdated Project Summaries of these Days.
    func summarize(days: [Date]) {
        Task { await summarizer.summarize(days: days, calendar: data.calendar) }
    }

    /// Creates this one or generates it again, even when it was edited by hand.
    func regenerateSummary(day: Date, projectID: MockProject.ID?) {
        Task { await summarizer.regenerate(day: day, projectID: projectID, calendar: data.calendar) }
    }

    // MARK: Working hours

    /// The Target Hours valid today.
    var currentTargetHours: TargetHoursPeriod {
        _ = historyRevision
        return projectBook.currentTargetHours(calendar: data.calendar)
    }

    var plannedTargetHours: TargetHoursPeriod? {
        _ = historyRevision
        return projectBook.plannedTargetHours(calendar: data.calendar)
    }

    /// What new Target Hours from this Day on would replace.
    func targetHoursReplaced(from validFrom: Date) -> [TargetHoursPeriod] {
        _ = historyRevision
        return projectBook.targetHoursReplaced(from: validFrom, calendar: data.calendar)
    }

    var overtimeStart: OvertimeStart {
        _ = historyRevision
        return projectBook.overtimeStart(calendar: data.calendar)
    }

    var selectableOvertimeStartDates: ClosedRange<Date> {
        projectBook.selectableOvertimeStartDates(calendar: data.calendar)
    }

    /// Changes Target Hours, Days Off or the Overtime Balance's start on the core. `undoName` as in `editHistory`:
    /// only edits of Days Off can be undone. Returns whether it was saved; a dialog stays open otherwise.
    @discardableResult
    func editWorkingHours(undoName: String? = nil, _ edit: (ProjectBook) throws -> Void) -> Bool {
        attempt { try editHistory(undoName: undoName, edit) }
    }

    // MARK: Away Time

    /// Passes a system event (AwayMonitor) to the core.
    func handleSystemEvent(_ event: (ProjectBook) -> Void) {
        let before = projectBook.historyRevision
        event(projectBook)
        if projectBook.historyRevision != before { historyChanged() }
    }

    /// Resolves the pending Away Time in the core; `false` when saving failed and the question stays.
    func resolveAwayTime(_ assignment: AwayTimeAssignment, thenTracking: Bool) -> Bool {
        guard projectBook.pendingAwayTime != nil else { return true }
        let message = String(localized: "Your answer could not be saved. Please try again.", comment: "Hint after saving the Away Time failed")
        guard attempt(message, { try projectBook.resolveAwayTime(assignment, thenTracking: thenTracking) }) else { return false }
        historyChanged()
        return true
    }

    /// Parses the Input Line against the real Projects, in the input line's terms.
    func parseInputLine(_ text: String) -> Result<InputLineCommand, InputLineError> {
        switch projectBook.parseInputLine(text) {
        case let .success(.start(description, project)): .success(.start(description: description, projectID: project?.id))
        case .success(.stop): .success(.stop)
        case let .failure(rejection): .failure(InputLineError(rejection))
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

    /// Whether Time Entries use the Project; then it cannot be deleted.
    func hasTimeEntries(projectID: MockProject.ID) -> Bool {
        _ = historyRevision
        return projectBook.project(projectID).map(projectBook.hasTimeEntries) == true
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

    /// Refused while Time Entries use the Project.
    func deleteProject(_ id: MockProject.ID) throws {
        guard let project = projectBook.project(id) else { return }
        defer { syncProjects() }
        try projectBook.delete(project)
        data = data.deletingProject(id)
        // Like its stored Project Summaries.
        summaryDrafts = summaryDrafts.filter { $0.key.projectID != id }
    }

    private func historyChanged() {
        historyRevision += 1
        refresh()
        onChange?()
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

/// A Project Summary's text while it is edited, one bullet per line.
@MainActor
@Observable
final class SummaryDraft {
    var text: String
    private let original: String
    var isChanged: Bool { text != original }

    init(text: String) {
        self.text = text
        original = text
    }
}

extension MockActivity {
    /// The core's Activity in the prototype UI's terms, with the same id.
    init(_ activity: Activity) {
        self.init(id: activity.id, description: activity.descriptionText, projectID: activity.project?.id)
    }
}

extension MockTimeEntry {
    /// The core's Time Entry in the prototype UI's terms, with the same id; `nil` without an Activity.
    init?(_ entry: TimeEntry) {
        guard let activity = entry.activity else { return nil }
        self.init(id: entry.id, activityID: activity.id, start: entry.start, end: entry.end)
    }
}

extension InputLineError {
    init(_ rejection: InputLineRejection) {
        self = switch rejection {
        case .empty: .empty
        case let .unknownProject(name): .unknownProject(name)
        case .multipleProjects: .multipleProjects
        case .missingDescription: .missingDescription
        }
    }
}
