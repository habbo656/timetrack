import Foundation
import SwiftData

/// Why a Project command is refused.
public enum ProjectError: Error, Equatable, Sendable {
    case emptyName
    /// A name is a single word (docs/adr/0004).
    case nameContainsWhitespace
    /// Another Project, archived or not, has this name, ignoring case (as `@Name` matches).
    case nameTaken
    /// Deleting would destroy tracked history; archive the Project instead.
    case hasTimeEntries
    /// It was deleted meanwhile.
    case missing
}

/// The app's data on a SwiftData store: Projects and their lifecycle rules, Activities and Time Entries
/// with tracking (Tracker.swift) and Input Line suggestions (Suggestions.swift), the stored settings
/// (Settings.swift), Target Hours, Days Off and the Overtime Balance (WorkingHours.swift), and Project Summaries
/// (ProjectSummaries.swift, Summarizer.swift).
@MainActor
public final class ProjectBook {
    let context: ModelContext

    /// The current time; injected so that tests and pinned app runs control it. The core never reads
    /// the system clock itself.
    public var clock: () -> Date

    /// Told when ending the running Time Entry discards it because it ended within the minute it started
    /// (Tracker.swift), so the app can name the lost Activity to the user.
    public var onDiscard: ((DiscardedTimeEntry) -> Void)?

    /// Told when an automatically tracked meeting has ended (Meetings.swift), so the app can ask what it was about. Its
    /// Time Entry may already be named by hand. The second is the Activity it interrupted, if any.
    public var onMeetingEnded: ((_ meeting: TimeEntry, _ interrupted: Activity?) -> Void)?

    /// Reported to `onDiscard` once they are saved.
    var unsavedDiscards: [DiscardedTimeEntry] = []
    /// Whether `savingOnce` saves at its end.
    private var isSavingLater = false
    /// Makes every save fail, for tests.
    var simulatedSaveFailure: (any Error)?

    /// Tracking stopped automatically and the user has not answered yet (AwayTime.swift).
    var away: AwayState?
    var isScreenLocked = false
    var isAsleep = false
    /// The call using the microphone, and when the app last saw one (Meetings.swift).
    var call: CallState?
    var lastInCallAt = Date.distantPast
    /// The no-timer reminder's state (Reminder.swift).
    var reminder = ReminderState()

    /// Counts the saves that changed Time Entries or Activities, so that the app notices changes without comparing them.
    public private(set) var historyRevision = 0
    /// `nil` until `historyIndex` is first read.
    var loadedHistoryIndex: HistoryIndex?
    /// The latest answer of `activitiesByRecentUse`, valid for this revision of the history and this minute.
    var recentUse: (revision: Int, minute: Date, activities: [Activity])?

    /// Opens the store at `url`, migrating one of an earlier version after copying it (StoreSchema.swift), or an in-memory store when `inMemory` (tests, snapshots).
    public init(inMemory: Bool = false, url: URL? = nil, clock: @escaping () -> Date = { .now }) throws {
        self.clock = clock
        let container = if let url, !inMemory {
            try StoreFile.open(at: url, now: clock())
        } else {
            try ModelContainer(for: Schema(versionedSchema: StoreSchemaV2.self),
                               configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        context = ModelContext(container)
    }

    /// All Projects, archived or not, in the order they were created.
    public var projects: [Project] {
        fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.createdAt)]))
    }

    /// The Project with this id, archived or not.
    public func project(_ id: UUID) -> Project? {
        projects.first { $0.id == id }
    }

    /// Why `name` cannot name the Project `id` (`nil`: a new Project); `nil` when it can.
    public func nameError(_ name: String, for id: UUID?) -> ProjectError? {
        let name = Self.normalizedName(name)
        if name.isEmpty { return .emptyName }
        if name.contains(where: \.isWhitespace) { return .nameContainsWhitespace }
        let taken = projects.contains { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }
        return taken ? .nameTaken : nil
    }

    @discardableResult
    public func createProject(id: UUID = UUID(), name: String, description: String?, colorHex: String) throws -> Project {
        if let error = nameError(name, for: nil) { throw error }
        let createdAt = max(clock(), (projects.last?.createdAt ?? .distantPast).addingTimeInterval(0.001))
        let project = Project(id: id, name: Self.normalizedName(name), descriptionText: Self.normalizedDescription(description),
                              colorHex: colorHex, createdAt: createdAt)
        context.insert(project)
        try save()
        return project
    }

    public func rename(_ project: Project, to name: String) throws {
        if let error = nameError(name, for: project.id) { throw error }
        project.name = Self.normalizedName(name)
        try save()
    }

    /// Changes name, description and colour in one save: all of them or, when refused, none.
    public func update(_ project: Project, name: String, description: String?, colorHex: String) throws {
        if let error = nameError(name, for: project.id) { throw error }
        project.name = Self.normalizedName(name)
        project.descriptionText = Self.normalizedDescription(description)
        project.colorHex = colorHex
        try save()
    }

    public func recolor(_ project: Project, to colorHex: String) throws {
        project.colorHex = colorHex
        try save()
    }

    /// An empty description removes it.
    public func changeDescription(of project: Project, to description: String?) throws {
        project.descriptionText = Self.normalizedDescription(description)
        try save()
    }

    /// The Project is no longer offered in the Input Line but stays in history and Reports.
    public func archive(_ project: Project) throws {
        project.isArchived = true
        try save()
    }

    public func unarchive(_ project: Project) throws {
        project.isArchived = false
        try save()
    }

    /// The Projects `@` autocomplete offers: all but the archived ones.
    public var autocompleteProjects: [Project] {
        projects.filter { !$0.isArchived }
    }

    public func hasTimeEntries(_ project: Project) -> Bool {
        project.activities.contains { !$0.timeEntries.isEmpty }
    }

    /// Deletes a Project that has no Time Entries; one with Time Entries can only be archived.
    public func delete(_ project: Project) throws {
        if hasTimeEntries(project) { throw ProjectError.hasTimeEntries }
        for activity in project.activities { context.delete(activity) }
        deleteSummaries(of: project)
        removeFromPlannedEntries(project)
        removeFromCalendarDecisions(project)
        context.delete(project)
        try save()
    }

    /// Saves the pending changes; when that fails, discards them so the store and the context agree.
    func save() throws {
        guard !isSavingLater else { return }
        let changes = HistoryChanges(context)
        defer { unsavedDiscards = [] }
        do {
            if let simulatedSaveFailure { throw simulatedSaveFailure }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        guard !changes.isEmpty else { return }
        historyRevision += 1
        loadedHistoryIndex?.apply(changes)
        for discarded in unsavedDiscards { onDiscard?(discarded) }
    }

    /// Runs several changes that each save, such as of settings, as one: either all of them are stored or none.
    public func savingOnce(_ changes: () throws -> Void) throws {
        isSavingLater = true
        do {
            defer { isSavingLater = false }
            try changes()
        } catch {
            context.rollback()
            unsavedDiscards = []
            throw error
        }
        try save()
    }

    /// Saves what the app does by itself, with nobody waiting for the outcome: a failure is only logged, and the caller
    /// must cope with it.
    func saveUnattended(_ purpose: String) -> Bool {
        do {
            try save()
            return true
        } catch {
            NSLog("Timetrack: cannot store \(purpose): \(error)")
            return false
        }
    }

    /// Runs a change that saves. When it fails, the state kept outside the store is as before, too.
    func restoringStateOnFailure<Result>(_ change: () throws -> Result) throws -> Result {
        let before = (away: away, reminder: reminder, call: call)
        do {
            return try change()
        } catch {
            (away, reminder, call) = before
            throw error
        }
    }

    /// Empty when the store cannot be read, which is logged: it must not pass for an empty history unnoticed.
    func fetch<Model: PersistentModel>(_ descriptor: FetchDescriptor<Model>) -> [Model] {
        do {
            return try context.fetch(descriptor)
        } catch {
            NSLog("Timetrack: cannot read \(Model.self): \(error)")
            return []
        }
    }

    /// Without surrounding spaces and the `@` of the Input Line.
    static func normalizedName(_ name: String) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.hasPrefix("@") ? String(name.dropFirst()) : name
    }

    static func normalizedDescription(_ description: String?) -> String? {
        let description = description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return description.isEmpty ? nil : description
    }
}
