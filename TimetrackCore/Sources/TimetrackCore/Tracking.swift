import Foundation
import SwiftData

/// What the user does, written as free text, optionally assigned to a Project (GLOSSARY.md).
@Model
public final class Activity {
    @Attribute(.unique) public private(set) var id: UUID
    public internal(set) var descriptionText: String
    public internal(set) var project: Project?
    @Relationship(deleteRule: .cascade, inverse: \TimeEntry.activity)
    public internal(set) var timeEntries: [TimeEntry] = []

    init(id: UUID = UUID(), descriptionText: String, project: Project?) {
        self.id = id
        self.descriptionText = descriptionText
        self.project = project
    }
}

/// One tracked interval of an Activity (GLOSSARY.md); `end` is `nil` while it runs.
@Model
public final class TimeEntry {
    @Attribute(.unique) public private(set) var id: UUID
    public internal(set) var activity: Activity?
    public internal(set) var start: Date
    public internal(set) var end: Date?

    init(id: UUID = UUID(), activity: Activity, start: Date) {
        self.id = id
        self.activity = activity
        self.start = start
    }
}
