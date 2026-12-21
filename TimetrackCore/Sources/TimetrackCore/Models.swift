import Foundation
import SwiftData

/// A named group of Activities (GLOSSARY.md). The name is a single word, the `@Name` handle of the
/// Input Line (docs/adr/0004).
@Model
public final class Project {
    @Attribute(.unique) public private(set) var id: UUID
    public internal(set) var name: String
    /// Optional longer designation, shown as "Name · Description"; never matched by `@`.
    public internal(set) var descriptionText: String?
    /// sRGB hex, e.g. "#3B82F6".
    public internal(set) var colorHex: String
    public internal(set) var isArchived: Bool
    /// Keeps the order in which Projects were created.
    var createdAt: Date
    @Relationship(deleteRule: .deny, inverse: \Activity.project)
    public internal(set) var activities: [Activity] = []

    init(id: UUID, name: String, descriptionText: String?, colorHex: String, createdAt: Date) {
        self.id = id
        self.name = name
        self.descriptionText = descriptionText
        self.colorHex = colorHex
        self.isArchived = false
        self.createdAt = createdAt
    }
}
