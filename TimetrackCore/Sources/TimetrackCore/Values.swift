import Foundation

// Copies of the stored models for views and editors, which must not read a SwiftData model after its deletion. They have
// the models' ids.

public struct MockProject: Identifiable, Hashable, Sendable {
    public let id: UUID
    /// A single word, written as `@Name` in the input line.
    public var name: String
    /// Optional longer designation, shown next to the name; never used for `@Name`.
    public var description: String?
    /// sRGB hex, e.g. "#3B82F6".
    public var colorHex: String
    public var isArchived: Bool

    public init(id: UUID, name: String, description: String?, colorHex: String, isArchived: Bool) {
        self.id = id
        self.name = name
        self.description = description
        self.colorHex = colorHex
        self.isArchived = isArchived
    }

    /// The stored Project's values.
    public init(_ project: Project) {
        self.init(id: project.id, name: project.name, description: project.descriptionText, colorHex: project.colorHex,
                  isArchived: project.isArchived)
    }
}

public struct MockActivity: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var description: String
    public var projectID: MockProject.ID?

    public init(id: UUID, description: String, projectID: MockProject.ID?) {
        self.id = id
        self.description = description
        self.projectID = projectID
    }

    /// The stored Activity's values.
    public init(_ activity: Activity) {
        self.init(id: activity.id, description: activity.descriptionText, projectID: activity.project?.id)
    }
}

public struct MockTimeEntry: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var activityID: MockActivity.ID
    public var start: Date
    /// `nil` while the Time Entry is running.
    public var end: Date?

    public var isRunning: Bool { end == nil }

    public init(id: UUID, activityID: MockActivity.ID, start: Date, end: Date?) {
        self.id = id
        self.activityID = activityID
        self.start = start
        self.end = end
    }

    /// The stored Time Entry's values; `nil` without an Activity.
    public init?(_ entry: TimeEntry) {
        guard let activity = entry.activity else { return nil }
        self.init(id: entry.id, activityID: activity.id, start: entry.start, end: entry.end)
    }
}

/// The Projects as the views show them, and the calendar.
public struct MockDataSet: Sendable {
    public let calendar: Calendar
    /// All Projects, archived or not, in the order they were created.
    public var projects: [MockProject]

    public init(projects: [MockProject], calendar: Calendar = .timetrack) {
        self.projects = projects
        self.calendar = calendar
    }

    public func project(_ id: MockProject.ID?) -> MockProject? {
        guard let id else { return nil }
        return projects.first { $0.id == id }
    }
}
