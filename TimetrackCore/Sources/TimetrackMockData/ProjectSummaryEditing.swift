import Foundation

// Project Summaries edited in the Report on mock data, for the Phase 1 prototype (ticket #12).
// Phase 2 replaces it with TimetrackCore's Project Summaries (#25).

extension MockDataSet {
    /// Stores a Project Summary written by hand, one bullet per line; an empty text removes it
    /// and an unchanged one keeps it as it is.
    public func settingProjectSummary(day: Date, projectID: MockProject.ID?, text: String) -> MockDataSet {
        let bullets = text.split(separator: "\n")
            .map { line in
                let line = line.trimmingCharacters(in: .whitespaces)
                let marker = ["• ", "- ", "* "].first(where: line.hasPrefix)
                return String(line.dropFirst(marker?.count ?? 0)).trimmingCharacters(in: .whitespaces)
            }
            .filter { !$0.isEmpty }
        var copy = self
        if projectSummaries.contains(where: { $0.day == day && $0.projectID == projectID && $0.bullets == bullets }) { return copy }
        copy.projectSummaries.removeAll { $0.day == day && $0.projectID == projectID }
        if !bullets.isEmpty {
            copy.projectSummaries.append(MockProjectSummary(
                id: UUID(), day: day, projectID: projectID, bullets: bullets, isEdited: true, isOutdated: false))
        }
        return copy
    }
}
