import Foundation
import SwiftData

/// What a submitted Input Line asks for.
public enum ParsedInputLine: Equatable {
    /// Start tracking the Activity with this description and Project (`nil`: No Project).
    case start(description: String, project: Project?)
    case stop

    /// Written out: the compiler sees the `Equatable` that `@Model` gives `Project` only in some file batches,
    /// so the synthesized version failed to build on machines with few cores.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case let (.start(lhsDescription, lhsProject), .start(rhsDescription, rhsProject)):
            lhsDescription == rhsDescription && lhsProject === rhsProject
        case (.stop, .stop): true
        default: false
        }
    }
}

/// Why an Input Line cannot be submitted; nothing changes.
public enum InputLineRejection: Error, Equatable, Sendable {
    case empty
    /// `@Name` names no non-archived Project; carries the name as typed.
    case unknownProject(String)
    /// `@` words naming different Projects.
    case multipleProjects
    /// Only `@Name`, no description.
    case missingDescription
}

/// A Time Entry discarded because it ended within the minute it started; its Activity's description and
/// Project name, taken before the deletion.
public struct DiscardedTimeEntry: Equatable, Sendable {
    public let activityDescription: String
    public let projectName: String?

    public init(activityDescription: String, projectName: String?) {
        self.activityDescription = activityDescription
        self.projectName = projectName
    }

    /// The same with a long description or Project name cut at its end, so that a sentence naming them
    /// stays short enough to be shown in full.
    public var shortened: DiscardedTimeEntry {
        DiscardedTimeEntry(activityDescription: Self.shorten(activityDescription, to: 100),
                           projectName: projectName.map { Self.shorten($0, to: 40) })
    }

    /// `text` on one line, with at most `limit` characters including the ellipsis.
    private static func shorten(_ text: String, to limit: Int) -> String {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard line.count > limit else { return line }
        return line.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…"
    }
}

/// Starting and stopping tracking (spec #5, stories 3–16). At most one Time Entry runs; times are
/// taken from `clock` and stored to the minute.
extension ProjectBook {
    /// Parses the Input Line: free text with `@Name` (a single word) for one non-archived Project anywhere,
    /// matched ignoring case, or the literal `stop`.
    public func parseInputLine(_ text: String) -> Result<ParsedInputLine, InputLineRejection> {
        parseInputLine(text, projects: autocompleteProjects)
    }

    /// Parses with `@Name` matching one of `projects`.
    func parseInputLine(_ text: String, projects: [Project]) -> Result<ParsedInputLine, InputLineRejection> {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return .failure(.empty) }
        if words.count == 1, words[0].caseInsensitiveCompare("stop") == .orderedSame { return .success(.stop) }
        var project: Project?
        var descriptionWords: [String] = []
        for word in words {
            if word.hasPrefix("@"), word.count > 1 {
                let name = String(word.dropFirst())
                guard let named = projects.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })
                else { return .failure(.unknownProject(name)) }
                if let project, project != named { return .failure(.multipleProjects) }
                project = named
            } else {
                descriptionWords.append(word)
            }
        }
        guard !descriptionWords.isEmpty else { return .failure(.missingDescription) }
        return .success(.start(description: descriptionWords.joined(separator: " "), project: project))
    }

    /// Submits the Input Line: starts the Activity it names or stops tracking. Throws `InputLineRejection`
    /// and changes nothing when the text cannot be parsed.
    public func submitInputLine(_ text: String) throws {
        switch parseInputLine(text) {
        case let .success(.start(description, project)): try start(description, project: project)
        case .success(.stop): try stopTracking()
        case let .failure(rejection): throw rejection
        }
    }

    /// Starts tracking the Activity with this description and Project now, reusing it when the combination
    /// exists. The running Time Entry ends at that moment; when it already belongs to this Activity, it keeps running.
    /// Starting or stopping by hand while away discards the Away Time.
    @discardableResult
    public func start(_ description: String, project: Project?) throws -> TimeEntry {
        try restoringStateOnFailure { try startNow(description, project: project) }
    }

    private func startNow(_ description: String, project: Project?) throws -> TimeEntry {
        let now = currentMinute
        reminder = ReminderState()
        let wasAway = away != nil
        discardAway()
        if let running = runningTimeEntry, let activity = running.activity,
           Self.isSame(activity, description: description, project: project) {
            // What discarding the Away Time changed.
            if wasAway { try save() }
            return running
        }
        call?.isOverridden = true
        deleteBooking()
        endRunningTimeEntry(at: now)
        let activity = findOrInsertActivity(description: description, project: project)
        let entry = TimeEntry(activity: activity, start: now)
        context.insert(entry)
        try save()
        return entry
    }

    /// Ends the running Time Entry now; does nothing while idle. Discards Away Time, if any.
    public func stopTracking() throws {
        try restoringStateOnFailure { try stopNow() }
    }

    private func stopNow() throws {
        discardAway()
        if call?.entryID != nil { call?.isOverridden = true }
        deleteBooking()
        guard runningTimeEntry != nil else { return try save() }
        // The user is active and nothing runs any more: the reminder's delay starts now.
        reminder = ReminderState(activeSince: clock())
        endRunningTimeEntry(at: currentMinute)
        try save()
    }

    /// The Time Entry without an end, if any.
    public var runningTimeEntry: TimeEntry? {
        fetch(FetchDescriptor<TimeEntry>(predicate: #Predicate { $0.end == nil })).first
    }

    /// All Activities.
    public var activities: [Activity] {
        fetch(FetchDescriptor<Activity>())
    }

    /// All Time Entries by start.
    public var timeEntries: [TimeEntry] {
        fetch(FetchDescriptor<TimeEntry>(sortBy: [SortDescriptor(\.start)]))
    }

    /// The latest Time Entry that does not run.
    public var lastFinishedTimeEntry: TimeEntry? {
        fetchTimeEntries(#Predicate { $0.end != nil }, by: SortDescriptor(\.start, order: .reverse), limit: 1).first
    }

    /// The earliest Time Entry.
    var firstTimeEntry: TimeEntry? {
        fetchTimeEntries(#Predicate { _ in true }, by: SortDescriptor(\.start), limit: 1).first
    }

    /// The Activity with this id.
    public func activity(_ id: UUID) -> Activity? {
        fetch(FetchDescriptor<Activity>(predicate: #Predicate { $0.id == id })).first
    }

    /// The Time Entry with this id.
    public func timeEntry(_ id: UUID) -> TimeEntry? {
        fetch(FetchDescriptor<TimeEntry>(predicate: #Predicate { $0.id == id })).first
    }

    /// Tracked minutes on the Day containing `moment`, the running Time Entry counted up to now: each Project's
    /// (and No Project's) time rounded to the nearest step of the grid, then summed (spec #5, story 82).
    public func trackedMinutes(onDayOf moment: Date, calendar: Calendar, roundingGridMinutes: Int) -> Int {
        report(days: [moment], calendar: calendar, roundingGridMinutes: roundingGridMinutes, runningUntil: currentMinute)[0].trackedMinutes
    }

    // MARK: Internals

    /// The clock's time cut to the minute, like every stored Time Entry (spec #5, story 84).
    var currentMinute: Date {
        Date(timeIntervalSinceReferenceDate: (clock().timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }

    /// Ends the running Time Entry at `moment`, when the user stops or switches by hand. One ended within the minute it started is discarded, together
    /// with its Activity once that has no Time Entries left, and reported to `onDiscard`. When the clock went back behind its start, it is
    /// kept and ends at its start: its real length is unknown, and deleting it would lose the record. Does not save.
    func endRunningTimeEntry(at moment: Date) {
        guard let running = runningTimeEntry else { return }
        guard moment == running.start else {
            running.end = max(moment, running.start)
            return
        }
        discard(running)
    }

    /// Deletes a Time Entry ended within the minute it started, and reports it to `onDiscard` once that is saved. Does not save.
    func discard(_ entry: TimeEntry) {
        let activity = entry.activity
        let discarded = DiscardedTimeEntry(activityDescription: activity?.descriptionText ?? "",
                                           projectName: activity?.project?.name)
        remove(entry)
        unsavedDiscards.append(discarded)
    }

    /// The Activity with this description and Project, added when the combination is new. Does not save.
    func findOrInsertActivity(description: String, project: Project?) -> Activity {
        if let existing = activities.first(where: { Self.isSame($0, description: description, project: project) }) { return existing }
        let activity = Activity(descriptionText: description, project: project)
        context.insert(activity)
        return activity
    }

    /// An Activity is identified by its description and Project.
    static func isSame(_ activity: Activity, description: String, project: Project?) -> Bool {
        activity.project?.id == project?.id && activity.descriptionText == description
    }
}
