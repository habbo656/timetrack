import Foundation
import SwiftData

/// A changed Activity would equal this existing one; merging them needs the user's confirmation.
public struct ActivityCollision: Error, Equatable, Sendable {
    public let existingID: UUID
    public let description: String

    public init(existingID: UUID, description: String) {
        self.existingID = existingID
        self.description = description
    }
}

/// A typed Activity: description with optional `@Name`.
public struct ParsedActivity: Equatable {
    public let description: String
    /// `nil`: No Project.
    public let project: Project?

    public init(description: String, project: Project?) {
        self.description = description
        self.project = project
    }

    /// Written out for the same reason as `ParsedInputLine`'s.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.description == rhs.description && lhs.project === rhs.project
    }
}

/// Correcting Activities by hand, for all their Time Entries (spec #5, stories 54, 62 and 63).
extension ProjectBook {
    /// Renames an Activity or changes its Project, for all its Time Entries. When that makes it equal to an existing
    /// Activity, throws `ActivityCollision` and changes nothing, unless `merging`: then its Time Entries move to the
    /// existing one and it disappears.
    public func update(_ activity: Activity, description: String, project: Project?, merging: Bool = false) throws {
        let existing = activities.first { $0 != activity && Self.isSame($0, description: description, project: project) }
        if let existing {
            guard merging else { throw ActivityCollision(existingID: existing.id, description: existing.descriptionText) }
            for entry in Array(activity.timeEntries) { entry.activity = existing }
            deleteIfUnused(activity)
        } else {
            activity.descriptionText = description
            activity.project = project
        }
        try save()
    }

    /// Parses an Activity in the Input Line's syntax; `stop` is no Activity. `kept` stays valid as `@Name` although
    /// archived, so an Activity on it can be edited.
    public func parseActivity(_ text: String, keeping kept: Project? = nil) -> Result<ParsedActivity, InputLineRejection> {
        parseInputLine(text, projects: projects.filter { !$0.isArchived || $0 == kept }).flatMap { line in
            switch line {
            case let .start(description, project): .success(ParsedActivity(description: description, project: project))
            case .stop: .failure(.missingDescription)
            }
        }
    }

    /// The Activity as it would be typed, e.g. "Checkout API @Acme".
    public func inputText(for activity: Activity) -> String {
        inputText(activity.descriptionText, project: activity.project)
    }

    public func inputText(_ description: String, project: Project?) -> String {
        [description, project.map { "@\($0.name)" }].compactMap { $0 }.joined(separator: " ")
    }
}
