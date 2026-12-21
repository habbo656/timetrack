import Foundation

// The input line's behaviour on mock data, for the Phase 1 prototype (ticket #8).
// Phase 2 replaces it with TimetrackCore's "submit input line text" command and suggestions query.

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

    /// Up to 8 previous Activities matching `text`, most recently used first. The text without `@` words
    /// must be a substring of the description or of the Project's name or description; an `@` word keeps
    /// Activities whose Project name starts with it. Activities on archived Projects are never suggested.
    public func activitySuggestions(for text: String) -> [MockActivity] {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let projectPrefixes = words.filter { $0.hasPrefix("@") && $0.count > 1 }.map { $0.dropFirst() }
        let query = words.filter { !$0.hasPrefix("@") }.joined(separator: " ")

        func matches(_ activity: MockActivity) -> Bool {
            let project = project(activity.projectID)
            for prefix in projectPrefixes {
                guard let project, project.name.lowercased().hasPrefix(prefix.lowercased()) else { return false }
            }
            guard !query.isEmpty else { return true }
            return [activity.description, project?.name, project?.description]
                .compactMap { $0 }
                .contains { $0.localizedCaseInsensitiveContains(query) }
        }

        return Array(activitiesByRecentUse().filter(matches).prefix(8))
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
        guard let prefix = wordBeingTyped(in: text), prefix.hasPrefix("@") else { return [] }
        let name = prefix.dropFirst()
        let matches = projects
            .filter { !$0.isArchived && $0.name.lowercased().hasPrefix(name.lowercased()) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if matches.count == 1, matches[0].name.caseInsensitiveCompare(name) == .orderedSame { return [] }
        return matches
    }

    /// `text` with the `@` word being typed replaced by `@Name ` of `project`.
    public func completingProject(_ project: MockProject, in text: String) -> String {
        let word = wordBeingTyped(in: text) ?? ""
        return String(text.dropLast(word.count)) + "@\(project.name) "
    }

    /// The last word when the text does not end in whitespace.
    private func wordBeingTyped(in text: String) -> Substring? {
        guard let last = text.last, !last.isWhitespace else { return nil }
        return text.split(whereSeparator: \.isWhitespace).last
    }

    /// The data set tracking the Activity with this description and Project from `moment`: the running
    /// Time Entry ends there, and the Activity is reused when the combination exists.
    public func startingActivity(description: String, projectID: MockProject.ID?, at moment: Date) -> MockDataSet {
        var copy = stoppingTracking(at: moment)
        let activityID: MockActivity.ID
        if let existing = copy.activities.first(where: { $0.description == description && $0.projectID == projectID }) {
            activityID = existing.id
        } else {
            activityID = UUID()
            copy.activities.append(MockActivity(id: activityID, description: description, projectID: projectID))
        }
        copy.timeEntries.append(MockTimeEntry(id: UUID(), activityID: activityID, start: moment, end: nil))
        return copy
    }

    /// The non-archived Project with this name, ignoring case.
    func activeProject(named name: String) -> MockProject? {
        projects.first { !$0.isArchived && $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}
