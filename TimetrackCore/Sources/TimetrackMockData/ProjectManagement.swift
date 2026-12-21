import Foundation

// Project management on mock data, for the Phase 1 prototype (ticket #13).
// Phase 2 replaces it with TimetrackCore's Project commands.

/// Why a Project name is refused (docs/adr/0004: a single word).
public enum ProjectNameError: Error, Equatable, Sendable {
    case empty
    case containsWhitespace
    /// Another Project, archived or not, has this name (ignoring case).
    case taken
}

extension MockDataSet {
    /// Why `name` cannot be the name of the Project `id` (`nil`: a new Project).
    public func projectNameError(_ name: String, for id: MockProject.ID?) -> ProjectNameError? {
        let name = Self.normalizedProjectName(name)
        if name.isEmpty { return .empty }
        if name.contains(where: \.isWhitespace) { return .containsWhitespace }
        return projects.contains { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame } ? .taken : nil
    }

    /// Creates a Project (`id: nil`) or changes an existing one.
    public func savingProject(_ id: MockProject.ID?, name: String, description: String, colorHex: String) -> Result<(data: MockDataSet, id: MockProject.ID), ProjectNameError> {
        if let error = projectNameError(name, for: id) { return .failure(error) }
        let description = description.trimmingCharacters(in: .whitespacesAndNewlines)
        var project = project(id) ?? MockProject(id: UUID(), name: "", description: nil, colorHex: "", isArchived: false)
        project.name = Self.normalizedProjectName(name)
        project.description = description.isEmpty ? nil : description
        project.colorHex = colorHex
        var copy = self
        if let index = projects.firstIndex(where: { $0.id == project.id }) {
            copy.projects[index] = project
        } else {
            copy.projects.append(project)
        }
        return .success((copy, project.id))
    }

    public func settingProject(_ id: MockProject.ID, archived: Bool) -> MockDataSet {
        var copy = self
        for index in copy.projects.indices where copy.projects[index].id == id { copy.projects[index].isArchived = archived }
        return copy
    }

    public func hasTimeEntries(projectID: MockProject.ID) -> Bool {
        timeEntries.contains { activity($0.activityID)?.projectID == projectID }
    }

    /// Unchanged while the Project has Time Entries.
    public func deletingProject(_ id: MockProject.ID) -> MockDataSet {
        guard !hasTimeEntries(projectID: id) else { return self }
        var copy = self
        copy.projects.removeAll { $0.id == id }
        copy.projectSummaries.removeAll { $0.projectID == id }
        return copy
    }

    /// Without surrounding spaces and the `@` of the input line.
    private static func normalizedProjectName(_ name: String) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.hasPrefix("@") ? String(name.dropFirst()) : name
    }
}
