import Foundation
import SwiftData

/// Input Line suggestions: previous Activities to resume in a keystroke (spec #5, stories 8 and 36).
extension ProjectBook {
    /// The most suggestions the Input Line shows.
    public static let suggestionLimit = 8

    /// Up to 8 previous Activities matching `text`, most recently used first. The text without its `@` words
    /// must be a substring of the description or of the Project's name or description, ignoring case; each
    /// `@` word keeps the Activities whose Project name starts with it. Activities of archived Projects are
    /// never suggested. With a `prefix`, only Activities whose description starts with it.
    public func suggestions(for text: String, startingWith prefix: String = "") -> [Activity] {
        let words = text.split(whereSeparator: \.isWhitespace)
        let projectPrefixes = words.filter { $0.hasPrefix("@") && $0.count > 1 }.map { $0.dropFirst() }
        let query = words.filter { !$0.hasPrefix("@") }.joined(separator: " ")

        func matches(_ activity: Activity) -> Bool {
            if activity.project?.isArchived == true { return false }
            if !prefix.isEmpty, !activity.descriptionText.hasPrefix(prefix) { return false }
            for prefix in projectPrefixes {
                guard let name = activity.project?.name, name.lowercased().hasPrefix(prefix.lowercased()) else { return false }
            }
            guard !query.isEmpty else { return true }
            return [activity.descriptionText, activity.project?.name, activity.project?.descriptionText]
                .compactMap { $0 }
                .contains { $0.localizedCaseInsensitiveContains(query) }
        }

        return Array(activitiesByRecentUse.lazy.filter(matches).prefix(Self.suggestionLimit))
    }

    /// Starts tracking a suggested Activity now, like submitting its description and Project.
    @discardableResult
    public func start(_ activity: Activity) throws -> TimeEntry {
        try start(activity.descriptionText, project: activity.project)
    }

    /// All Activities, the one used last first; an Activity's last use is the latest end of its Time Entries,
    /// the running one counted as now. Kept until the history or the minute changes, since the Input Line asks at every keystroke.
    public var activitiesByRecentUse: [Activity] {
        let now = currentMinute
        if let recentUse, recentUse.revision == historyRevision, recentUse.minute == now { return recentUse.activities }
        var lastUse: [UUID: Date] = [:]
        for entry in historyIndex.entries.values {
            guard let activityID = entry.activityID else { continue }
            lastUse[activityID] = max(lastUse[activityID] ?? .distantPast, entry.end ?? max(now, entry.start))
        }
        let sorted = activities.sorted { lastUse[$0.id, default: .distantPast] > lastUse[$1.id, default: .distantPast] }
        // Not after a failed read, so that the next query tries again.
        if loadedHistoryIndex != nil, !sorted.isEmpty { recentUse = (historyRevision, now, sorted) }
        return sorted
    }
}
