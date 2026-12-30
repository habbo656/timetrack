import Foundation
import SwiftData

/// What the user can take over: a Planned Entry or a Calendar Event.
public protocol PlannedTime {
    var start: Date { get }
    var end: Date { get }
}

extension PlannedTime {
    public var interval: DateInterval { DateInterval(start: start, end: end) }
}

/// What taking over a Planned Entry does to one Time Entry it overlaps.
public struct TakeOverChange: Identifiable, Equatable, Sendable {
    /// Some of the Time Entry's time that stays.
    public struct Part: Equatable, Sendable {
        public let start: Date
        /// `nil`: it keeps running.
        public let end: Date?
    }

    /// The Time Entry's.
    public let id: UUID
    public let activityDescription: String
    public let start: Date
    /// `nil` while it runs.
    public let end: Date?
    /// Before and after the Planned Entry; empty when the Time Entry is removed.
    public let rest: [Part]
}

/// Taking over a Planned Entry or a Calendar Event into the tracked time (tickets #1 and #3, docs/adr/0015). It wins over what was tracked: overlapped
/// Time Entries are shortened, split or removed. One that has ended becomes a Time Entry; an ongoing one becomes the
/// running Activity from its planned start, booked until its planned end (Booking.swift).
extension ProjectBook {
    /// Only what has started can be tracked time, and no more than a Time Entry may last; events may be longer.
    public func canTakeOver(_ plan: some PlannedTime) -> Bool {
        plan.start <= currentMinute && plan.interval.duration <= Self.maximumDuration
    }

    /// Whether it would become the running Activity.
    public func isOngoing(_ plan: some PlannedTime) -> Bool { canTakeOver(plan) && plan.end > currentMinute }

    /// The Time Entries taking it over would change, by start; for the preview.
    public func takeOverChanges(_ plan: some PlannedTime) -> [TakeOverChange] {
        overlapped(by: plan).map { entry, rest in
            TakeOverChange(id: entry.id, activityDescription: entry.activity?.descriptionText ?? "", start: entry.start, end: entry.end, rest: rest)
        }
    }

    /// Takes over what is stored under `id`, with this Project. Does nothing when it is gone; throws `inFuture` before its start.
    public func takeOverPlannedEntry(_ id: UUID, project: Project?) throws {
        guard let stored = storedPlannedEntry(id) else { return }
        try takeOver(PlannedEntryValue(stored), description: stored.descriptionText, project: project) { context.delete(stored) }
    }

    /// Takes over the event as passed, also when a refresh has changed it since; it is not offered again.
    public func takeOver(_ event: CalendarEvent, project: Project?) throws {
        try takeOver(event, description: event.title, project: project) { decide(event, project: project, isHidden: false) }
    }

    // MARK: Internals

    /// `finish` runs before saving.
    private func takeOver(_ plan: some PlannedTime, description: String, project: Project?, finish: () -> Void) throws {
        guard plan.start <= currentMinute else { throw TimeEntryEditError.inFuture }
        guard canTakeOver(plan) else { throw TimeEntryEditError.tooLong }
        try restoringStateOnFailure {
            let isOngoing = isOngoing(plan), overlapped = overlapped(by: plan)
            // Like starting by hand.
            if isOngoing {
                reminder = ReminderState()
                discardAway()
                call?.isOverridden = true
                deleteBooking()
                context.insert(StoredBooking(until: plan.end))
            }
            // Before cutting the others, so that its Activity does not disappear with one of them.
            let entry = TimeEntry(activity: findOrInsertActivity(description: description, project: project), start: plan.start)
            entry.end = isOngoing ? nil : plan.end
            context.insert(entry)
            for (entry, rest) in overlapped { cut(entry, to: rest) }
            finish()
            try saveEdit()
        }
    }

    /// The Time Entries it overlaps, with what stays of them.
    private func overlapped(by plan: some PlannedTime) -> [(entry: TimeEntry, rest: [TakeOverChange.Part])] {
        let isOngoing = isOngoing(plan), end = isOngoing ? currentMinute : plan.end
        var entries = timeEntries(from: plan.start, to: end)
        // At the plan's very start there is no overlap yet, but only one can run.
        if isOngoing, let running = runningTimeEntry, !entries.contains(running) { entries.append(running) }
        return entries.map { entry in
            var rest: [TakeOverChange.Part] = []
            if entry.start < plan.start { rest.append(.init(start: entry.start, end: plan.start)) }
            if let entryEnd = entry.end {
                if entryEnd > end { rest.append(.init(start: end, end: entryEnd)) }
            } else if !isOngoing {
                rest.append(.init(start: end, end: nil))
            }
            return (entry, rest)
        }
    }

    /// The last part keeps the Time Entry's id, which a call or its being the running one refers to. Does not save.
    private func cut(_ entry: TimeEntry, to rest: [TakeOverChange.Part]) {
        guard let last = rest.last, let activity = entry.activity else { return remove(entry) }
        for part in rest.dropLast() {
            let earlier = TimeEntry(activity: activity, start: part.start)
            earlier.end = part.end
            context.insert(earlier)
        }
        entry.start = last.start
        entry.end = last.end
    }
}
