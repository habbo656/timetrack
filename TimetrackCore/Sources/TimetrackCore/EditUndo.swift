import Foundation
import SwiftData

/// What `ProjectBook.undo` needs to take back one edit: all it changed, before and after. Kept in memory only.
public struct EditUndo {
    struct EntryState: Equatable {
        let id: UUID
        let activityID: UUID?
        let start: Date
        /// `nil` while it runs.
        var end: Date?
    }

    struct ActivityState: Equatable {
        let id: UUID
        let description: String
        let projectID: UUID?
    }

    struct DaysOffState: Equatable {
        let id: UUID
        let firstDay: Int
        let lastDay: Int
    }

    struct PlannedState: Equatable {
        let id: UUID
        let description: String
        let projectID: UUID?
        let start: Date
        let end: Date
    }

    /// A Calendar Event taken over or hidden.
    struct DecisionState: Equatable {
        let seriesID: String?
        let projectID: UUID?
        let isHidden: Bool
        let decidedAt: Date
    }

    /// `before` is `nil` for something the edit added, `after` for something it removed.
    struct Change<State: Equatable> {
        let before: State?
        let after: State?
    }

    let entries: [UUID: Change<EntryState>]
    let activities: [UUID: Change<ActivityState>]
    let daysOff: [UUID: Change<DaysOffState>]
    let planned: [UUID: Change<PlannedState>]
    /// By the event's id.
    let decisions: [String: Change<DecisionState>]
    /// The booked end; taking over a Planned Entry changes it. `nil`: it did not change.
    let booking: Change<Date>?
    /// The beginning of the call whose rest the edit kept from being tracked, as starting by hand does.
    let overriddenCall: Date?
    /// The Activities of the changed Time Entries as they were, changed or not: they may disappear until the undo.
    let entryActivities: [ActivityState]
}

public enum EditUndoError: Error, Equatable, Sendable {
    /// What was tracked or changed since the edit contradicts the undo; nothing changes.
    case changedSince
}

/// Undoing edits of Time Entries, Activities, Days Off, Planned Entries and what was decided about Calendar Events (ticket #53). Several edits are undone latest first.
extension ProjectBook {
    /// Runs an edit and returns what undoes it; `nil` when it changed nothing. Throws what the edit throws.
    public func recordingUndo(of edit: () throws -> Void) throws -> EditUndo? {
        let before = EditableState(self), wasOverridden = call?.isOverridden
        try edit()
        let after = EditableState(self)
        let entries = Self.changes(from: before.entries, to: after.entries)
        let activities = Self.changes(from: before.activities, to: after.activities)
        let daysOff = Self.changes(from: before.daysOff, to: after.daysOff)
        let planned = Self.changes(from: before.planned, to: after.planned)
        let decisions = Self.changes(from: before.decisions, to: after.decisions)
        let booking = before.booking == after.booking ? nil : EditUndo.Change(before: before.booking, after: after.booking)
        guard !(entries.isEmpty && activities.isEmpty && daysOff.isEmpty && planned.isEmpty && decisions.isEmpty && booking == nil) else { return nil }
        let activityIDs = Set(entries.values.compactMap { $0.before?.activityID })
        return EditUndo(entries: entries, activities: activities, daysOff: daysOff, planned: planned, decisions: decisions,
                        booking: booking, overriddenCall: wasOverridden == false && call?.isOverridden == true ? call?.since : nil,
                        entryActivities: activityIDs.compactMap { before.activities[$0] })
    }

    /// Restores what the edit changed. Tracking goes on meanwhile: a Time Entry that was running keeps the end it got
    /// since, or is discarded when it ended within the minute it started, as in `endRunningTimeEntry`. When the edit
    /// deleted it, it runs again or ends where a later one starts.
    public func undo(_ undo: EditUndo) throws {
        let current = EditableState(self)
        // Everything is checked before the first change.
        let entries = try restoredEntries(undo, current: current.entries)
        let activities = try restoredActivities(undo, current: current.activities)
        guard undo.daysOff.allSatisfy({ current.daysOff[$0.key] == $0.value.after }),
              undo.planned.allSatisfy({ current.planned[$0.key] == $0.value.after }),
              undo.decisions.allSatisfy({ current.decisions[$0.key] == $0.value.after }) else { throw EditUndoError.changedSince }

        let wasRunning = runningTimeEntry != nil
        for (state, project) in activities { restore(state, project: project) }
        restore(entries, replacing: undo.entries.keys)
        restoreDaysOff(undo.daysOff)
        restorePlanned(undo.planned)
        restoreDecisions(undo.decisions)
        // One changed or removed since stays like that.
        if let booking = undo.booking, current.booking == booking.after {
            deleteBooking()
            if let before = booking.before { context.insert(StoredBooking(until: before)) }
        }
        try saveEdit()
        if !wasRunning, runningTimeEntry != nil { reminder = ReminderState() }
        restoreCall(undo)
    }

    /// The call during which an edit is undone goes on as if the edit had not been made.
    private func restoreCall(_ undo: EditUndo) {
        guard let call else { return }
        let ranBefore = undo.entries.values.compactMap(\.before).first { $0.end == nil }
        // Unless something else was started by hand since.
        if call.since == undo.overriddenCall, let ranBefore, runningTimeEntry?.id == ranBefore.id { self.call?.isOverridden = false }
        // It interrupted a Time Entry that the edit had added: what ran before the edit continues after it, or nothing if
        // nothing ran. Keeping the interrupted Activity would bring back what the user has just undone.
        if let interrupted = call.previous?.entryID, let change = undo.entries[interrupted], change.before == nil {
            let activity = ranBefore.flatMap { ran in undo.entryActivities.first { $0.id == ran.activityID } }
            self.call?.previous = activity.map {
                .init(entryID: ranBefore.flatMap { timeEntry($0.id) }?.id, description: $0.description, projectID: $0.projectID)
            }
        }
    }

    // MARK: Checking

    /// The changed Time Entries as they will be; throws when they changed since or would overlap others.
    private func restoredEntries(_ undo: EditUndo, current: [UUID: EditUndo.EntryState]) throws -> [EditUndo.EntryState] {
        /// The end since then of the one that ran after the edit; `.some(nil)` while it still runs.
        var endSince: Date??
        for (id, change) in undo.entries {
            var expected = change.after
            if let after = change.after, after.end == nil, let now = current[id] {
                endSince = .some(now.end)
                expected?.end = now.end
            }
            guard current[id] == expected else { throw EditUndoError.changedSince }
        }

        let others = current.values.filter { undo.entries[$0.id] == nil }
        var restored = undo.entries.values.compactMap(\.before)
        if let running = restored.firstIndex(where: { $0.end == nil }) {
            let start = restored[running].start
            let end = endSince ?? others.map(\.start).filter { $0 >= start }.min()
            if let end, end < start { throw EditUndoError.changedSince }
            restored[running].end = end
            if end == start { restored.remove(at: running) }
        }

        let all = (restored + others).sorted { $0.start < $1.start }
        let restoredIDs = Set(restored.map(\.id))
        for (index, entry) in all.enumerated() {
            for later in all[(index + 1)...].prefix(while: { $0.start < entry.end ?? .distantFuture })
            where restoredIDs.contains(entry.id) || restoredIDs.contains(later.id) {
                throw EditUndoError.changedSince
            }
        }
        return restored
    }

    /// The Activities to change back or to add again, with their Projects; throws when one or its Project is gone.
    private func restoredActivities(_ undo: EditUndo,
                                    current: [UUID: EditUndo.ActivityState]) throws -> [(EditUndo.ActivityState, Project?)] {
        var states = undo.entryActivities.filter { undo.activities[$0.id] == nil && current[$0.id] == nil }
        for (id, change) in undo.activities {
            // One the edit added disappears with its last Time Entry.
            guard let before = change.before else { continue }
            guard current[id] == change.after else { throw EditUndoError.changedSince }
            states.append(before)
        }
        return try states.map { state in
            let project = state.projectID.flatMap(project)
            guard project?.id == state.projectID else { throw EditUndoError.changedSince }
            return (state, project)
        }
    }

    // MARK: Restoring (does not save)

    /// Keeps the Activity's id, which earlier edits refer to: an identical Activity tracked since is merged into it.
    private func restore(_ state: EditUndo.ActivityState, project: Project?) {
        let identical = activities.filter { $0.id != state.id && Self.isSame($0, description: state.description, project: project) }
        let restored: Activity
        if let existing = activity(state.id) {
            existing.descriptionText = state.description
            existing.project = project
            restored = existing
        } else {
            restored = Activity(id: state.id, descriptionText: state.description, project: project)
            context.insert(restored)
        }
        for other in identical {
            for entry in Array(other.timeEntries) { entry.activity = restored }
            deleteIfUnused(other)
        }
    }

    private func restore(_ states: [EditUndo.EntryState], replacing ids: some Sequence<UUID>) {
        let existing = Dictionary(uniqueKeysWithValues: timeEntries.map { ($0.id, $0) })
        let activities = Dictionary(uniqueKeysWithValues: activities.map { ($0.id, $0) })
        let restoredIDs = Set(states.map(\.id))
        for state in states {
            guard let activity = state.activityID.flatMap({ activities[$0] }) else { continue }
            let entry = existing[state.id] ?? TimeEntry(id: state.id, activity: activity, start: state.start)
            if existing[state.id] == nil { context.insert(entry) }
            entry.activity = activity
            entry.start = state.start
            entry.end = state.end
        }
        for id in ids where !restoredIDs.contains(id) {
            if let entry = existing[id] { context.delete(entry) }
        }
        for activity in activities.values { deleteIfUnused(activity) }
    }

    private func restoreDaysOff(_ changes: [UUID: EditUndo.Change<EditUndo.DaysOffState>]) {
        let stored = Dictionary(uniqueKeysWithValues: storedDaysOff.map { ($0.id, $0) })
        for (id, change) in changes {
            switch (stored[id], change.before) {
            case let (period?, before?):
                period.firstDay = before.firstDay
                period.lastDay = before.lastDay
            case let (nil, before?):
                context.insert(StoredDaysOff(id: id, firstDay: before.firstDay, lastDay: before.lastDay))
            case let (period?, nil):
                context.delete(period)
            case (nil, nil): break
            }
        }
    }

    /// A Project deleted since is No Project, as for the Planned Entries that were there.
    private func restorePlanned(_ changes: [UUID: EditUndo.Change<EditUndo.PlannedState>]) {
        for (id, change) in changes {
            if let stored = storedPlannedEntry(id) { context.delete(stored) }
            guard let before = change.before else { continue }
            context.insert(StoredPlannedEntry(id: id, descriptionText: before.description, projectID: before.projectID.flatMap(project)?.id,
                                              start: before.start, end: before.end))
        }
    }

    /// A Project deleted since is No Project here, too.
    private func restoreDecisions(_ changes: [String: EditUndo.Change<EditUndo.DecisionState>]) {
        for stored in storedCalendarDecisions where changes[stored.eventID] != nil { context.delete(stored) }
        for (id, change) in changes {
            guard let before = change.before else { continue }
            context.insert(StoredCalendarDecision(eventID: id, seriesID: before.seriesID, projectID: before.projectID.flatMap(project)?.id,
                                                  isHidden: before.isHidden, decidedAt: before.decidedAt))
        }
    }

    // MARK: Recording

    /// Everything an edit can change, by id.
    private struct EditableState {
        let entries: [UUID: EditUndo.EntryState]
        let activities: [UUID: EditUndo.ActivityState]
        let daysOff: [UUID: EditUndo.DaysOffState]
        let planned: [UUID: EditUndo.PlannedState]
        let decisions: [String: EditUndo.DecisionState]
        let booking: Date?

        @MainActor init(_ book: ProjectBook) {
            entries = book.historyIndex.entries.mapValues { .init(id: $0.id, activityID: $0.activityID, start: $0.start, end: $0.end) }
            activities = Dictionary(uniqueKeysWithValues: book.activities.map {
                ($0.id, .init(id: $0.id, description: $0.descriptionText, projectID: $0.project?.id))
            })
            daysOff = Dictionary(uniqueKeysWithValues: book.storedDaysOff.map {
                ($0.id, .init(id: $0.id, firstDay: $0.firstDay, lastDay: $0.lastDay))
            })
            planned = Dictionary(uniqueKeysWithValues: book.storedPlannedEntries.map {
                ($0.id, .init(id: $0.id, description: $0.descriptionText, projectID: $0.projectID, start: $0.start, end: $0.end))
            })
            decisions = Dictionary(uniqueKeysWithValues: book.storedCalendarDecisions.map {
                ($0.eventID, .init(seriesID: $0.seriesID, projectID: $0.projectID, isHidden: $0.isHidden, decidedAt: $0.decidedAt))
            })
            booking = book.storedBooking?.until
        }
    }

    private static func changes<ID, State>(from before: [ID: State], to after: [ID: State]) -> [ID: EditUndo.Change<State>] {
        var changes: [ID: EditUndo.Change<State>] = [:]
        for id in Set(before.keys).union(after.keys) where before[id] != after[id] {
            changes[id] = .init(before: before[id], after: after[id])
        }
        return changes
    }
}
