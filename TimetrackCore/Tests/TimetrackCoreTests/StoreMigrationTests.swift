import CoreData
import Foundation
import Testing
import SwiftData
@testable import TimetrackCore // only to list the versions and to write a store of none

/// Opening stores written by released versions (ticket #95). `Stores` holds one of each, written by that version's own
/// code with demo data: never regenerate or change them.
@MainActor
struct StoreMigrationTests {
    static let calendar = {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    let folder = URL.temporaryDirectory.appending(path: "StoreMigrationTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    var url: URL { folder.appending(path: "Timetrack.store") }
    var backups: URL { folder.appending(path: "Backups") }

    func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        Self.calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    /// Opens a copy of the store that `version` wrote.
    func open(_ version: String) throws -> ProjectBook {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stored = try #require(Bundle.module.url(forResource: version, withExtension: "store", subdirectory: "Stores"))
        try FileManager.default.copyItem(at: stored, to: url)
        return try ProjectBook(url: url, clock: { at(15, 10) })
    }

    func removeFolder() { try? FileManager.default.removeItem(at: folder) }

    @Test(arguments: ["v0.2.0", "v0.3.0", "v1.0.0"]) func aReleasedVersionsStoreKeepsItsContent(version: String) throws {
        defer { removeFolder() }
        let book = try open(version), calendar = Self.calendar

        #expect(book.projects.map(\.name) == ["Acme", "Legacy"])
        #expect(book.projects.map(\.descriptionText) == ["Acme Portal", nil])
        #expect(book.projects.map(\.colorHex) == ["#3B82F6", "#8B5CF6"])
        #expect(book.projects.map(\.isArchived) == [false, true])
        #expect(book.timeEntries.map { $0.activity?.descriptionText } == ["Checkout API", "Team standup", "Migration", "Checkout API"])
        #expect(book.timeEntries.map { $0.activity?.project?.name } == ["Acme", nil, "Legacy", "Acme"])
        #expect(book.timeEntries.map(\.start) == [at(14, 8), at(14, 10, 30), at(14, 11), at(15, 9)])
        #expect(book.timeEntries.map(\.end) == [at(14, 10, 30), at(14, 11), at(14, 12, 15), nil])
        #expect(book.activities.count == 3)
        #expect(book.daysOff(calendar: calendar).map { [$0.first, $0.last] } == [[at(24), at(31)]])
        let monday = book.report(days: [at(14)], calendar: calendar, roundingGridMinutes: 15, runningUntil: at(15, 10))[0]
        #expect(monday.projects.map { $0.summary?.bullets } == [["Worked on the checkout API"], nil, ["Daily with the team"]])
        #expect(monday.projects.map { $0.summary?.isEdited } == [false, nil, true])
        #expect(monday.projects.allSatisfy { $0.summary?.isOutdated != true })
        #expect(book.gapLimitMinutes == 20)
        #expect(book.roundingGridMinutes == 30)
        #expect(!book.showsWeekend)
        #expect(book.summaryLanguage == .german)
        #expect(book.menuBarDisplay == "duration")
        #expect(book.languageModelSource == .appleIntelligence)
        #expect(book.overtimeStart(calendar: calendar).date == at(14))
        // The heartbeat of 9:30 survived, too.
        book.appLaunched()
        #expect(book.pendingAwayTime?.start == at(15, 9, 30))
    }

    /// Earlier versions launched at login without asking and stored nothing about it (#143).
    @Test(arguments: ["v0.2.0", "v0.3.0"]) func launchAtLoginStaysOnForAnEarlierVersionsUser(version: String) throws {
        defer { removeFolder() }
        let book = try open(version)
        #expect(book.storedSettings?.launchesAtLogin == nil)
        #expect(book.launchesAtLogin)
    }

    @Test func launchAtLoginStaysOnForAnEarlierVersionsUserWhoOnlySawTheIntroduction() throws {
        let book = try ProjectBook(inMemory: true)
        book.settingsForChange.wasIntroductionShown = true
        try book.save()
        #expect(book.launchesAtLogin)
    }

    @Test func theStoreOfV020IsMigrated() throws {
        defer { removeFolder() }
        let book = try open("v0.2.0"), calendar = Self.calendar
        #expect(book.currentTargetHours(calendar: calendar).weekMinutes == 4 * 480 + 360)
        #expect(book.overtimeStart(calendar: calendar).openingBalanceMinutes == 0)
        #expect(book.summarizesWithModel)
        // What came later can be used.
        try book.setTargetHours(weekMinutes: 1800, workingDays: [.monday, .tuesday], validFrom: at(15), calendar: calendar)
        let reopened = try ProjectBook(url: url, clock: { at(15, 10) })
        #expect(reopened.currentTargetHours(calendar: calendar).weekMinutes == 1800)
    }

    @Test(arguments: ["v0.3.0", "v1.0.0"]) func theStoreOfV1KeepsWhatCameWithIt(version: String) throws {
        defer { removeFolder() }
        let book = try open(version), calendar = Self.calendar
        #expect(book.currentTargetHours(calendar: calendar).weekMinutes == 1800)
        #expect(book.overtimeStart(calendar: calendar).openingBalanceMinutes == -195)
        #expect(!book.summarizesWithModel)
        // What came later can be used.
        #expect(!book.tracksMeetings)
        try book.setTracksMeetings(true)
        try book.book(until: at(15, 11))
        let reopened = try ProjectBook(url: url, clock: { at(15, 10) })
        #expect(reopened.tracksMeetings)
        #expect(reopened.bookedUntil == at(15, 11))
    }

    /// Otherwise the store would count as one of no released version, which SwiftData migrates only if it can.
    @Test(arguments: [("v0.2.0", StoreSchemaV0.models), ("v0.3.0", StoreSchemaV1.models), ("v1.0.0", StoreSchemaV1.models)])
    func theFrozenModelsDescribeTheReleasedStores(version: String, models: [any PersistentModel.Type]) throws {
        defer { removeFolder() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stored = try #require(Bundle.module.url(forResource: version, withExtension: "store", subdirectory: "Stores"))
        try FileManager.default.copyItem(at: stored, to: url)
        let model = try #require(NSManagedObjectModel.makeManagedObjectModel(for: models))
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(ofType: NSSQLiteStoreType, at: url)
        #expect(model.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata))
    }

    @Test func aStoreIsCopiedBeforeItsMigrationOnly() throws {
        defer { removeFolder() }
        _ = try open("v0.2.0")
        let copies = try FileManager.default.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)
        #expect(copies.count == 1)
        let copy = try #require(copies.first).appending(path: "Timetrack.store")
        let original = try #require(Bundle.module.url(forResource: "v0.2.0", withExtension: "store", subdirectory: "Stores"))
        #expect(try Data(contentsOf: copy) == Data(contentsOf: original))
        // Migrated now: opening it again copies nothing.
        _ = try ProjectBook(url: url, clock: { at(16) })
        #expect(try FileManager.default.contentsOfDirectory(atPath: backups.path()).count == 1)
    }

    @Test func aCurrentOrNewStoreIsNotCopied() throws {
        defer { removeFolder() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try ProjectBook(url: url)
        _ = try ProjectBook(url: url)
        #expect(!FileManager.default.fileExists(atPath: backups.path()))
        _ = try ProjectBook(url: folder.appending(path: "New.store"))
        #expect(!FileManager.default.fileExists(atPath: backups.path()))
    }

    @Test func aStoreBetweenTwoVersionsIsCopiedAndMigrated() throws {
        defer { removeFolder() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            // Without the settings and all that came after them.
            let schema = Schema([StoreSchemaV0.Project.self, StoreSchemaV0.Activity.self, StoreSchemaV0.TimeEntry.self])
            let context = ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url)))
            context.insert(StoreSchemaV0.Project(id: UUID(), name: "Acme", descriptionText: nil, colorHex: "#3B82F6", createdAt: at(1)))
            try context.save()
        }
        let book = try ProjectBook(url: url, clock: { at(15) })
        #expect(book.projects.map(\.name) == ["Acme"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: backups.path()).count == 1)
    }

    @Test func aDamagedStoreIsLeftAsItIs() throws {
        defer { removeFolder() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let damaged = Data(repeating: 7, count: 5000)
        try damaged.write(to: url)
        #expect { try ProjectBook(url: url) } throws: { ($0 as? CocoaError)?.code == .fileReadCorruptFile }
        #expect(try Data(contentsOf: url) == damaged)
    }

    /// Changing a model without a new version would make every released store one of an unknown version.
    @Test func theVersionsLeadToTheCurrentModels() {
        #expect(StoreMigrationPlan.schemas.count == StoreMigrationPlan.stages.count + 1)
        #expect(StoreMigrationPlan.schemas.last?.versionIdentifier == StoreSchemaV2.versionIdentifier)
    }
}
