import Foundation
import SwiftData

/// The times of all Time Entries as plain values, for the few queries that need the whole history (the Overtime Balance,
/// the last use of Activities, undo): reading them from the store takes far longer than counting them. Loaded once and
/// brought up to date by each `ProjectBook.save()`, so it holds what is stored, not unsaved changes.
struct HistoryIndex {
    struct Entry {
        let id: UUID
        let activityID: UUID?
        let start: Date
        /// `nil` while it runs.
        let end: Date?

        init(_ entry: TimeEntry) {
            id = entry.id
            activityID = entry.activity?.id
            start = entry.start
            end = entry.end
        }
    }

    private(set) var entries: [UUID: Entry]
    /// Each Activity's Project; `.some(nil)`: No Project.
    private(set) var projects: [UUID: UUID?]

    init(entries: [TimeEntry], activities: [Activity]) {
        self.entries = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, Entry($0)) })
        projects = Dictionary(uniqueKeysWithValues: activities.map { ($0.id, $0.project?.id) })
    }

    mutating func apply(_ changes: HistoryChanges) {
        for id in changes.deletedEntries { entries[id] = nil }
        for id in changes.deletedActivities { projects.removeValue(forKey: id) }
        for entry in changes.entries { entries[entry.id] = Entry(entry) }
        for activity in changes.activities { projects.updateValue(activity.project?.id, forKey: activity.id) }
    }
}

/// The Time Entries and Activities the next save stores; taken before it, as the context forgets them.
struct HistoryChanges {
    let entries: [TimeEntry]
    let activities: [Activity]
    let deletedEntries: [UUID]
    let deletedActivities: [UUID]

    init(_ context: ModelContext) {
        let deleted = context.deletedModelsArray
        let deletedIDs = Set(deleted.map(\.persistentModelID))
        let stored = (context.insertedModelsArray + context.changedModelsArray).filter { !deletedIDs.contains($0.persistentModelID) }
        entries = stored.compactMap { $0 as? TimeEntry }
        activities = stored.compactMap { $0 as? Activity }
        deletedEntries = deleted.compactMap { ($0 as? TimeEntry)?.id }
        deletedActivities = deleted.compactMap { ($0 as? Activity)?.id }
    }

    var isEmpty: Bool { entries.isEmpty && activities.isEmpty && deletedEntries.isEmpty && deletedActivities.isEmpty }
}

extension ProjectBook {
    /// See `HistoryIndex`.
    var historyIndex: HistoryIndex {
        if let loadedHistoryIndex { return loadedHistoryIndex }
        do {
            let index = HistoryIndex(entries: try context.fetch(FetchDescriptor<TimeEntry>()),
                                     activities: try context.fetch(FetchDescriptor<Activity>()))
            loadedHistoryIndex = index
            return index
        } catch {
            // Not kept, so that the next query tries again.
            NSLog("Timetrack: cannot read the history: \(error)")
            return HistoryIndex(entries: [], activities: [])
        }
    }

    /// The Time Entries with time between the two moments, by start; the running one counts as endless. The store
    /// searches them, so this does not get slower as the history grows.
    func timeEntries(from start: Date, to end: Date) -> [TimeEntry] {
        let endless = Date.distantFuture
        return fetchTimeEntries(#Predicate { $0.start < end && ($0.end ?? endless) > start }, by: SortDescriptor(\.start))
    }

    func fetchTimeEntries(_ predicate: Predicate<TimeEntry>, by order: SortDescriptor<TimeEntry>, limit: Int? = nil) -> [TimeEntry] {
        var descriptor = FetchDescriptor<TimeEntry>(predicate: predicate, sortBy: [order])
        descriptor.fetchLimit = limit
        return fetch(descriptor)
    }
}
