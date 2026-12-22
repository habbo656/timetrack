import Foundation

/// An Activity as the Report's editors leave it.
public struct HistoryActivity: Equatable, Sendable {
    public let id: UUID
    public var description: String
    /// `nil`: No Project.
    public var projectID: UUID?

    public init(id: UUID, description: String, projectID: UUID?) {
        self.id = id
        self.description = description
        self.projectID = projectID
    }
}

/// A Time Entry as the Report's editors leave it; `end` is `nil` while it runs.
public struct HistoryTimeEntry: Equatable, Sendable {
    public let id: UUID
    public var activityID: UUID
    public var start: Date
    public var end: Date?

    public init(id: UUID, activityID: UUID, start: Date, end: Date?) {
        self.id = id
        self.activityID = activityID
        self.start = start
        self.end = end
    }
}

extension ProjectBook {
    /// Stores the history the Report's editors computed (the prototype's edit rules, until #24 brings the core's own
    /// commands): Activities and Time Entries are matched by id, changed ones updated, new ones added and missing ones
    /// deleted. A Time Entry whose Activity is not given is left out. The caller has checked the edit (no overlaps,
    /// nothing in the future); all of it is stored in one save or, when that fails, none.
    public func replaceHistory(activities newActivities: [HistoryActivity], timeEntries newEntries: [HistoryTimeEntry]) throws {
        var activityByID = Dictionary(uniqueKeysWithValues: activities.map { ($0.id, $0) })
        for record in newActivities {
            let project = record.projectID.flatMap(project)
            if let activity = activityByID[record.id] {
                activity.descriptionText = record.description
                activity.project = project
            } else {
                let activity = Activity(id: record.id, descriptionText: record.description, project: project)
                context.insert(activity)
                activityByID[record.id] = activity
            }
        }
        let entryByID = Dictionary(uniqueKeysWithValues: timeEntries.map { ($0.id, $0) })
        var kept = Set<UUID>()
        for record in newEntries {
            guard let activity = activityByID[record.activityID] else { continue }
            kept.insert(record.id)
            if let entry = entryByID[record.id] {
                entry.activity = activity
                entry.start = record.start
                entry.end = record.end
            } else {
                let entry = TimeEntry(id: record.id, activity: activity, start: record.start)
                entry.end = record.end
                context.insert(entry)
            }
        }
        for (id, entry) in entryByID where !kept.contains(id) { context.delete(entry) }
        let keptActivities = Set(newActivities.map(\.id))
        for (id, activity) in activityByID where !keptActivities.contains(id) { context.delete(activity) }
        try save()
    }
}
