import Foundation

// The input line's behaviour on mock data, for the Phase 1 prototype (ticket #8).
// Phase 2 replaced its suggestions with TimetrackCore's (#17); the rest follows.

/// What a submitted input line asks for.
public enum InputLineCommand: Equatable, Sendable {
    /// Start tracking the Activity with this description and Project (`nil`: No Project).
    case start(description: String, projectID: MockProject.ID?)
    case stop
}

/// Why an input line cannot be submitted.
public enum InputLineError: Error, Equatable, Sendable {
    case empty
    /// `@Name` names no non-archived Project; carries the name as typed.
    case unknownProject(String)
    /// `@` words naming different Projects.
    case multipleProjects
    /// Only `@Name`, no description.
    case missingDescription
}

extension MockDataSet {
    /// Parses the input line: free text, optionally with `@Name` (a single word) for one Project anywhere,
    /// or the literal `stop`.
    public func parseInputLine(_ text: String) -> Result<InputLineCommand, InputLineError> {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return .failure(.empty) }
        if words.count == 1, words[0].caseInsensitiveCompare("stop") == .orderedSame { return .success(.stop) }
        var projectID: MockProject.ID?
        var descriptionWords: [String] = []
        for word in words {
            if word.hasPrefix("@"), word.count > 1 {
                let name = String(word.dropFirst())
                guard let project = activeProject(named: name) else { return .failure(.unknownProject(name)) }
                if let projectID, projectID != project.id { return .failure(.multipleProjects) }
                projectID = project.id
            } else {
                descriptionWords.append(word)
            }
        }
        guard !descriptionWords.isEmpty else { return .failure(.missingDescription) }
        return .success(.start(description: descriptionWords.joined(separator: " "), projectID: projectID))
    }

    /// All Activities not on an archived Project, most recently used first (a running Time Entry counts as now).
    public func activitiesByRecentUse() -> [MockActivity] {
        var lastUse: [MockActivity.ID: Date] = [:]
        for entry in timeEntries {
            lastUse[entry.activityID] = max(lastUse[entry.activityID] ?? .distantPast, entry.end ?? now)
        }
        return activities
            .filter { project($0.projectID)?.isArchived != true }
            .sorted { lastUse[$0.id, default: .distantPast] > lastUse[$1.id, default: .distantPast] }
    }

    /// Non-archived Projects whose name starts with the `@` word at the end of `text` (the word being typed),
    /// by name. Empty when the text does not end in an `@` word, or when it already names the only match.
    public func projectCompletions(for text: String) -> [MockProject] {
        projectCompletions(for: text, at: text.endIndex)
    }

    /// The same for the `@` word that `cursor` is in or right after, anywhere in `text`.
    public func projectCompletions(for text: String, at cursor: String.Index) -> [MockProject] {
        let word = text[wordRange(in: text, at: cursor)]
        // In front of the `@`, something else is being typed.
        guard word.hasPrefix("@"), cursor > word.startIndex else { return [] }
        let name = word.dropFirst()
        let matches = projects
            .filter { !$0.isArchived && $0.name.lowercased().hasPrefix(name.lowercased()) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if matches.count == 1, matches[0].name.caseInsensitiveCompare(name) == .orderedSame { return [] }
        return matches
    }

    /// `text` with the `@` word being typed replaced by `@Name ` of `project`.
    public func completingProject(_ project: MockProject, in text: String) -> String {
        text[..<wordRange(in: text, at: text.endIndex).lowerBound] + "@\(project.name) "
    }

    /// `text` with the `@` word at `cursor` replaced by `@Name` of `project`, and the cursor right after it. Other words
    /// naming a Project disappear, since an Activity has only one; archived ones too, which stay valid while editing.
    /// Adds no space, unlike the Input Line's completion at the end of the text: here the rest of the text may follow.
    public func completingProject(_ project: MockProject, in text: String, at cursor: String.Index) -> (text: String, cursor: String.Index) {
        let word = wordRange(in: text, at: cursor)
        let before = removingProjects(from: text[..<word.lowerBound])
        var after = removingProjects(from: text[word.upperBound...])
        // A Project removed at the end leaves the whitespace in front of it.
        if after.last?.isWhitespace == true, text.last?.isWhitespace == false {
            after = String(after.reversed().drop(while: \.isWhitespace).reversed())
        }
        let completed = before + "@\(project.name)"
        // An index into `completed` is not guaranteed to be valid in the longer text.
        let text = completed + after
        return (text, String.Index(utf16Offset: completed.utf16.count, in: text))
    }

    /// `text` without the `@` words naming a Project, each with the whitespace that follows it.
    private func removingProjects(from text: Substring) -> String {
        var result = "", rest = text
        while let first = rest.first {
            let isSpace = first.isWhitespace
            let run = rest.prefix { $0.isWhitespace == isSpace }
            rest = rest[run.endIndex...]
            if !isSpace, run.hasPrefix("@"), projects.contains(where: { $0.name.caseInsensitiveCompare(run.dropFirst()) == .orderedSame }) {
                rest = rest.drop(while: \.isWhitespace)
            } else {
                result += run
            }
        }
        return result
    }

    /// The characters around `cursor` up to the next whitespace on both sides; empty between whitespace.
    private func wordRange(in text: String, at cursor: String.Index) -> Range<String.Index> {
        let start = text[..<cursor].lastIndex(where: \.isWhitespace).map(text.index(after:)) ?? text.startIndex
        let end = text[cursor...].firstIndex(where: \.isWhitespace) ?? text.endIndex
        return start..<end
    }

    /// The data set tracking the Activity with this description and Project from `moment`: the running
    /// Time Entry ends there, and the Activity is reused when the combination exists.
    public func startingActivity(description: String, projectID: MockProject.ID?, at moment: Date) -> MockDataSet {
        var copy = stoppingTracking(at: moment)
        let activityID = copy.findOrAddActivity(description: description, projectID: projectID)
        copy.timeEntries.append(MockTimeEntry(id: UUID(), activityID: activityID, start: moment, end: nil))
        return copy
    }

    /// The non-archived Project with this name, ignoring case.
    func activeProject(named name: String) -> MockProject? {
        projects.first { !$0.isArchived && $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// The Activity with this description and Project, added when the combination is new.
    mutating func findOrAddActivity(description: String, projectID: MockProject.ID?) -> MockActivity.ID {
        if let existing = activities.first(where: { $0.description == description && $0.projectID == projectID }) {
            return existing.id
        }
        let activity = MockActivity(id: UUID(), description: description, projectID: projectID)
        activities.append(activity)
        return activity.id
    }

    /// An Activity disappears with its last Time Entry.
    mutating func removeActivityIfUnused(_ id: MockActivity.ID) {
        guard !timeEntries.contains(where: { $0.activityID == id }) else { return }
        activities.removeAll { $0.id == id }
    }
}
