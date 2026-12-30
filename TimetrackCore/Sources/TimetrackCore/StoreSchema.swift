import CoreData
import Foundation
import SwiftData

// The versions of the store and the way from one to the next (docs/adr/0011). When a model changes:
// docs/agents/architecture.md, "Changing the schema".

/// The store as the version after v1.0.0 ships it. Its models are the ones the app uses.
enum StoreSchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Project.self, Activity.self, TimeEntry.self, StoredSettings.self, Heartbeat.self, StoredDaysOff.self,
         StoredProjectSummary.self, StoredTargetHours.self, StoredBooking.self, StoredPlannedEntry.self,
         StoredCalendarEvent.self, StoredCalendarDecision.self]
    }
}

/// All released versions, oldest first.
enum StoreMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [StoreSchemaV0.self, StoreSchemaV1.self, StoreSchemaV2.self] }
    static var stages: [MigrationStage] {
        // Adds the Target Hours' "valid from" dates and settings, all empty.
        [.lightweight(fromVersion: StoreSchemaV0.self, toVersion: StoreSchemaV1.self),
         // Adds the setting for tracking meetings, the booking of the running Time Entry, Planned Entries the calendar's events and settings, and the choice of the language model, all empty.
         .lightweight(fromVersion: StoreSchemaV1.self, toVersion: StoreSchemaV2.self)]
    }
}

/// The store could not be brought to the current version; the copy made before is untouched.
public struct StoreMigrationError: LocalizedError {
    public let underlying: any Error
    /// The folder with the copy.
    public let copy: URL

    public var errorDescription: String? { underlying.localizedDescription }
}

enum StoreFile {
    /// Opens the store at `url`, creating it when there is none. One written by an earlier version is copied before it is
    /// migrated; without a copy, nothing is migrated.
    static func open(at url: URL, now: Date) throws -> ModelContainer {
        let schema = Schema(versionedSchema: StoreSchemaV2.self)
        func container() throws -> ModelContainer {
            try ModelContainer(for: schema, migrationPlan: StoreMigrationPlan.self, configurations: ModelConfiguration(schema: schema, url: url))
        }
        guard try needsMigration(url) else { return try container() }
        let copy = try copyStore(at: url, now: now)
        do {
            return try container()
        } catch {
            NSLog("Timetrack: the store is of no released version: \(error)")
        }
        do {
            // Written by a build between two releases: SwiftData works out the difference itself, where it can.
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        } catch {
            throw StoreMigrationError(underlying: error, copy: copy)
        }
    }

    /// Whether the store's models differ from the current ones.
    private static func needsMigration(_ url: URL) throws -> Bool {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return false }
        guard let model = NSManagedObjectModel.makeManagedObjectModel(for: StoreSchemaV2.models) else { return true }
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(ofType: NSSQLiteStoreType, at: url)
        return !model.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata)
    }

    /// Copies the store with SQLite's files beside it, which may hold the latest changes, into a new folder in "Backups".
    private static func copyStore(at url: URL, now: Date) throws -> URL {
        let files = FileManager.default, folder = url.deletingLastPathComponent()
        let name = "Before update " + now.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
            timeZone: .current, calendar: Calendar(identifier: .gregorian)))
        let copy = folder.appending(path: "Backups", directoryHint: .isDirectory).appending(path: name, directoryHint: .isDirectory)
        // A second attempt within the same second must not mix with the first.
        if files.fileExists(atPath: copy.path(percentEncoded: false)) { try files.removeItem(at: copy) }
        try files.createDirectory(at: copy, withIntermediateDirectories: true)
        for suffix in ["", "-wal", "-shm"] {
            let source = folder.appending(path: url.lastPathComponent + suffix)
            guard files.fileExists(atPath: source.path(percentEncoded: false)) else { continue }
            try files.copyItem(at: source, to: copy.appending(path: url.lastPathComponent + suffix))
        }
        return copy
    }
}
