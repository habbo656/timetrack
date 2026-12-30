import Foundation
import SwiftData

/// The store as v0.3.0 and v1.0.0 wrote it. Frozen: these models only describe stores to migrate and must never change.
enum StoreSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Project.self, Activity.self, TimeEntry.self, StoredSettings.self, Heartbeat.self, StoredDaysOff.self,
         StoredProjectSummary.self, StoredTargetHours.self]
    }

    @Model
    final class Project {
        @Attribute(.unique) var id: UUID
        var name: String
        var descriptionText: String?
        var colorHex: String
        var isArchived: Bool
        var createdAt: Date
        @Relationship(deleteRule: .deny, inverse: \Activity.project)
        var activities: [Activity] = []

        init(id: UUID, name: String, descriptionText: String?, colorHex: String, createdAt: Date) {
            self.id = id
            self.name = name
            self.descriptionText = descriptionText
            self.colorHex = colorHex
            self.isArchived = false
            self.createdAt = createdAt
        }
    }

    @Model
    final class Activity {
        @Attribute(.unique) var id: UUID
        var descriptionText: String
        var project: Project?
        @Relationship(deleteRule: .cascade, inverse: \TimeEntry.activity)
        var timeEntries: [TimeEntry] = []

        init(id: UUID = UUID(), descriptionText: String, project: Project?) {
            self.id = id
            self.descriptionText = descriptionText
            self.project = project
        }
    }

    @Model
    final class TimeEntry {
        @Attribute(.unique) var id: UUID
        var activity: Activity?
        var start: Date
        var end: Date?

        init(id: UUID = UUID(), activity: Activity, start: Date) {
            self.id = id
            self.activity = activity
            self.start = start
        }
    }

    @Model
    final class StoredSettings {
        var menuBarDisplay: String?
        var inactivityMinutes: Int?
        var shortAwayMinutes: Int?
        var launchesAtLogin: Bool?
        var isReminderOn: Bool?
        var reminderDelayMinutes: Int?
        var reminderIntervalMinutes: Int?
        var showsWeekend: Bool?
        var roundingGridMinutes: Int?
        var gapLimitMinutes: Int?
        var targetMinutes: [Int]?
        var overtimeStartDay: Int?
        var openingBalanceMinutes: Int?
        var summarizesWithModel: Bool?
        var summaryLanguage: String?
        var summaryPrompt: String?
        var exportTemplate: String?
        var wasIntroductionShown: Bool?

        init() {}
    }

    @Model
    final class Heartbeat {
        var lastAliveAt: Date

        init(lastAliveAt: Date) {
            self.lastAliveAt = lastAliveAt
        }
    }

    @Model
    final class StoredDaysOff {
        @Attribute(.unique) var id: UUID
        var firstDay: Int
        var lastDay: Int

        init(firstDay: Int, lastDay: Int) {
            id = UUID()
            self.firstDay = firstDay
            self.lastDay = lastDay
        }
    }

    @Model
    final class StoredProjectSummary {
        var day: Int
        var projectID: UUID?
        var bullets: [String]
        var isEdited: Bool
        var isPlainList: Bool
        var source: String

        init(day: Int, projectID: UUID?, bullets: [String], isEdited: Bool, isPlainList: Bool, source: String) {
            self.day = day
            self.projectID = projectID
            self.bullets = bullets
            self.isEdited = isEdited
            self.isPlainList = isPlainList
            self.source = source
        }
    }

    @Model
    final class StoredTargetHours {
        var validFromDay: Int
        var minutesByWeekday: [Int]

        init(validFromDay: Int, minutesByWeekday: [Int]) {
            self.validFromDay = validFromDay
            self.minutesByWeekday = minutesByWeekday
        }
    }
}
