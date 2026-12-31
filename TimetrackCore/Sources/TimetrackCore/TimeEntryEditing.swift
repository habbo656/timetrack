import Foundation
import SwiftData

/// Why a Time Entry edit is refused; nothing changes.
public enum TimeEntryEditError: Error, Equatable, Sendable {
    /// Time Entries never overlap; carries the (first) conflicting one.
    case overlaps(ConflictingTimeEntry)
    case endNotAfterStart
    case inFuture
    /// Starts before `Calendar.earliestSelectableDay`, which it carries.
    case tooEarly(earliest: Date)
    /// Longer than `ProjectBook.maximumDuration`.
    case tooLong
    /// The running Time Entry ends only by stopping.
    case endOfRunning
    /// The split time is not strictly between start and end.
    case splitOutside
    /// Only Time Entries that touch each other can be merged.
    case notAdjacent
}

/// The Time Entry an edit would overlap, as it was when the edit was refused.
public struct ConflictingTimeEntry: Equatable, Sendable {
    public let id: UUID
    public let activityDescription: String
    public let start: Date
    /// `nil` while it runs.
    public let end: Date?

    public init(id: UUID, activityDescription: String, start: Date, end: Date?) {
        self.id = id
        self.activityDescription = activityDescription
        self.start = start
        self.end = end
    }
}

/// Correcting Time Entries by hand (spec #5, stories 52–61 and 64). Times are cut to the minute; a refused edit throws
/// `TimeEntryEditError` and changes nothing. `calendar` decides where the earliest selectable Day starts.
extension ProjectBook {
    /// The most time a Time Entry gets by entering or dragging its start and end, against mistyped dates. Tracking,
    /// Away Time, merging and filling gaps may exceed it: no date is typed there.
    static let maximumDuration: TimeInterval = 24 * 60 * 60

    /// Changes start, end and Activity in one save, for this Time Entry only. `end: nil` keeps the end, so a running
    /// Time Entry keeps running. The Activity is reused when the combination exists.
    public func update(_ entry: TimeEntry, start: Date, end: Date?, description: String, project: Project?,
                       calendar: Calendar = .timetrack) throws {
        try setTimes(of: entry, start: start, end: end, calendar: calendar)
        let previous = entry.activity
        entry.activity = findOrInsertActivity(description: description, project: project)
        if let previous { deleteIfUnused(previous) }
        try saveEdit()
    }

    /// Changes start and end only; `end` as in `update`.
    public func changeTimes(of entry: TimeEntry, start: Date, end: Date?,
                            calendar: Calendar = .timetrack) throws {
        try setTimes(of: entry, start: start, end: end, calendar: calendar)
        try saveEdit()
    }

    /// Adds a finished Time Entry; the Activity is reused when the combination exists.
    @discardableResult
    public func createTimeEntry(_ description: String, project: Project?, start: Date, end: Date,
                                calendar: Calendar = .timetrack) throws -> TimeEntry {
        let start = Self.minute(of: start), end = Self.minute(of: end)
        try checkInterval(from: start, to: end, of: nil, calendar: calendar)
        let entry = TimeEntry(activity: findOrInsertActivity(description: description, project: project), start: start)
        entry.end = end
        context.insert(entry)
        try saveEdit()
        return entry
    }

    /// Splits a Time Entry in two of the same Activity and returns the second part, which keeps running when `entry` ran.
    @discardableResult
    public func split(_ entry: TimeEntry, at moment: Date) throws -> TimeEntry {
        let moment = Self.minute(of: moment)
        guard let activity = entry.activity, entry.start < moment, moment < entry.end ?? currentMinute else {
            throw TimeEntryEditError.splitOutside
        }
        let second = TimeEntry(activity: activity, start: moment)
        second.end = entry.end
        context.insert(second)
        entry.end = moment
        try saveEdit()
        return second
    }

    /// Extends a Time Entry over an adjacent one, which disappears; the result keeps the Activity of `entry` and
    /// runs when either did.
    public func merge(_ entry: TimeEntry, with neighbour: TimeEntry) throws {
        let (previous, next) = adjacentTimeEntries(to: entry)
        if let previous, previous == neighbour {
            entry.start = neighbour.start
        } else if let next, next == neighbour {
            entry.end = neighbour.end
        } else {
            throw TimeEntryEditError.notAdjacent
        }
        remove(neighbour)
        try saveEdit()
    }

    /// Deleting the running Time Entry stops tracking.
    public func delete(_ entry: TimeEntry) throws {
        try deleting { remove(entry) }
    }

    /// Deletes only the part on the Day containing `day`; the Days before and after keep theirs. Deleting today's part
    /// of the running Time Entry stops tracking; after deleting an earlier Day's part, it runs on from the next midnight.
    public func delete(_ entry: TimeEntry, on day: Date, calendar: Calendar) throws {
        try deleting { remove(entry, on: day, calendar: calendar) }
    }

    /// The same for all Time Entries of an Activity.
    public func delete(_ activity: Activity, on day: Date, calendar: Calendar) throws {
        try deleting {
            for entry in Array(activity.timeEntries) { remove(entry, on: day, calendar: calendar) }
        }
    }

    // MARK: What the editors offer

    /// The Time Entries ending exactly where this one starts and starting exactly where it ends.
    public func adjacentTimeEntries(to entry: TimeEntry) -> (previous: TimeEntry?, next: TimeEntry?) {
        let id = entry.id, start = entry.start
        func first(_ predicate: Predicate<TimeEntry>) -> TimeEntry? {
            fetch(FetchDescriptor<TimeEntry>(predicate: predicate)).first
        }
        let previous = first(#Predicate { $0.end == start && $0.id != id })
        guard let end = entry.end else { return (previous, nil) }
        return (previous, first(#Predicate { $0.start == end && $0.id != id }))
    }

    /// The nearest Time Entries before and after this one on the same Day, whatever the gap. One spanning midnight has
    /// its previous one on the Day it starts, its next one on the Day it ends; a running one has no next one.
    public func nearestTimeEntries(to entry: TimeEntry, calendar: Calendar) -> (previous: TimeEntry?, next: TimeEntry?) {
        nearestTimeEntries(from: entry.start, to: entry.end, without: entry, calendar: calendar)
    }

    /// The same for a new Time Entry offered at `interval`.
    public func nearestTimeEntries(to interval: DateInterval, calendar: Calendar) -> (previous: TimeEntry?, next: TimeEntry?) {
        nearestTimeEntries(from: interval.start, to: interval.end, without: nil, calendar: calendar)
    }

    /// The interval offered for a new Time Entry at `moment`: 30 minutes from the quarter hour before it, shortened
    /// to fit between the neighbouring Time Entries and now. `nil` where time is already tracked and in the future.
    public func defaultInterval(at moment: Date) -> DateInterval? {
        guard let space = freeSpace(at: moment) else { return nil }
        let start = max(Self.step(ofMinutes: 15, before: moment), space.start)
        return DateInterval(start: start, end: min(start.addingTimeInterval(30 * 60), space.end))
    }

    /// The middle of a Time Entry, on a 5-minute step when one lies inside, otherwise on a full minute.
    public func defaultSplit(of entry: TimeEntry) -> Date {
        let middle = entry.start.addingTimeInterval((entry.end ?? currentMinute).timeIntervalSince(entry.start) / 2)
        let fiveMinutes = Self.step(ofMinutes: 5, before: middle)
        return fiveMinutes > entry.start ? fiveMinutes : Self.minute(of: middle)
    }

    // MARK: Internals

    /// The untracked time around `moment`, up to the neighbouring Time Entries and the current time; `entry` counts as
    /// untracked. `nil` where time is already tracked and in the future.
    func freeSpace(at moment: Date, without entry: TimeEntry? = nil) -> DateInterval? {
        let now = currentMinute, id = entry?.id ?? UUID()
        guard moment < now else { return nil }
        let tracked = #Predicate<TimeEntry> { $0.start <= moment && ($0.end ?? now) > moment && $0.id != id }
        guard fetchTimeEntries(tracked, by: SortDescriptor(\.start), limit: 1).isEmpty else { return nil }
        let next = fetchTimeEntries(#Predicate { $0.start > moment && $0.id != id }, by: SortDescriptor(\.start), limit: 1).first
        let nextStart = next?.start ?? .distantFuture
        return DateInterval(start: lastEnd(upTo: moment, without: entry) ?? .distantPast, end: min(nextStart, now))
    }

    /// The latest end of a finished Time Entry at `moment` or before.
    func lastEnd(upTo moment: Date, without entry: TimeEntry?) -> Date? {
        let id = entry?.id ?? UUID(), endless = Date.distantFuture
        return fetchTimeEntries(#Predicate { ($0.end ?? endless) <= moment && $0.id != id },
                                by: SortDescriptor(\.end, order: .reverse), limit: 1).first?.end
    }

    /// The earliest start of a Time Entry at `moment` or after.
    func firstStart(from moment: Date, without entry: TimeEntry?) -> Date? {
        let id = entry?.id ?? UUID()
        return fetchTimeEntries(#Predicate { $0.start >= moment && $0.id != id }, by: SortDescriptor(\.start), limit: 1).first?.start
    }

    /// A Time Entry ending at midnight belongs to the Day before.
    private func nearestTimeEntries(from start: Date, to end: Date?, without entry: TimeEntry?,
                                    calendar: Calendar) -> (previous: TimeEntry?, next: TimeEntry?) {
        let firstDay = calendar.startOfDay(for: start), id = entry?.id ?? UUID(), endless = Date.distantFuture
        let previous = fetchTimeEntries(
            #Predicate { ($0.end ?? endless) > firstDay && ($0.end ?? endless) <= start && $0.id != id },
            by: SortDescriptor(\.start, order: .reverse), limit: 1).first
        guard let end else { return (previous, nil) }
        let lastDay = calendar.startOfDay(for: max(start, end.addingTimeInterval(-1)))
        let dayEnd = calendar.nextDay(after: lastDay)
        return (previous, fetchTimeEntries(#Predicate { $0.start >= end && $0.start < dayEnd && $0.id != id },
                                           by: SortDescriptor(\.start), limit: 1).first)
    }

    /// Every time zone in use is offset by whole quarters of an hour, so steps of 5 and 15 minutes are
    /// steps of the local clock too.
    static func step(ofMinutes minutes: Int, before moment: Date) -> Date {
        let seconds = Double(minutes * 60)
        return Date(timeIntervalSinceReferenceDate: (moment.timeIntervalSinceReferenceDate / seconds).rounded(.down) * seconds)
    }

    /// Saves, and forgets Away Time the edit contradicts: the Time Entry the user left no longer ends where the Away
    /// Time starts, or time after that is tracked now.
    func saveEdit() throws {
        try restoringStateOnFailure {
            if let away {
                let start = away.start, endless = Date.distantFuture
                let endingThere = fetchTimeEntries(#Predicate { $0.end == start }, by: SortDescriptor(\.start))
                let trackedLater = fetchTimeEntries(#Predicate { ($0.end ?? endless) > start }, by: SortDescriptor(\.start))
                if !endingThere.contains(away.lastEntry) {
                    self.away = nil
                } else if trackedLater.contains(where: { !away.meetings.contains($0.id) }) {
                    discardAway()
                }
            }
            try save()
        }
    }

    private func deleting(_ change: () -> Void) throws {
        let wasRunning = runningTimeEntry != nil
        change()
        try saveEdit()
        // As after stopping by hand: nothing runs any more, the reminder's delay starts now.
        if wasRunning, runningTimeEntry == nil { reminder = ReminderState(activeSince: clock()) }
    }

    /// Cuts the Day containing `day` out of the Time Entry. Does not save.
    private func remove(_ entry: TimeEntry, on day: Date, calendar: Calendar) {
        let dayStart = calendar.startOfDay(for: day), dayEnd = calendar.nextDay(after: dayStart)
        let end = entry.end
        guard entry.start < dayEnd, end ?? .distantFuture > dayStart else { return }
        // A running one started again at midnight may still have no length.
        let continuesAfter = end.map { $0 > dayEnd } ?? (currentMinute >= dayEnd)
        switch (entry.start < dayStart, continuesAfter) {
        case (false, false): remove(entry)
        case (false, true): entry.start = dayEnd
        case (true, false): entry.end = dayStart
        case (true, true):
            guard let activity = entry.activity else { return }
            entry.end = dayStart
            let rest = TimeEntry(activity: activity, start: dayEnd)
            rest.end = end
            context.insert(rest)
        }
    }

    /// Deletes the Time Entry, and its Activity when that was the last one. Does not save.
    func remove(_ entry: TimeEntry) {
        let activity = entry.activity
        context.delete(entry)
        if let activity { deleteIfUnused(activity) }
    }

    /// Refuses times that cannot be stored. Does not save.
    private func setTimes(of entry: TimeEntry, start: Date, end: Date?, calendar: Calendar) throws {
        if entry.end == nil, end != nil { throw TimeEntryEditError.endOfRunning }
        let start = Self.minute(of: start), end = end.map(Self.minute) ?? entry.end
        try checkInterval(from: start, to: end, of: entry, calendar: calendar)
        entry.start = start
        entry.end = end
    }

    /// The earliest start an edit may give; a Time Entry stored with an earlier one keeps it, but does not get an even earlier one.
    func earliestStart(for entry: TimeEntry?, calendar: Calendar) -> Date {
        min(calendar.earliestSelectableDay, entry?.start ?? .distantFuture)
    }

    /// The longest duration an edit may give; a longer Time Entry, e.g. a forgotten one, can be shortened step by step.
    /// The running one counts up to now.
    func longestDuration(for entry: TimeEntry?) -> TimeInterval {
        max(Self.maximumDuration, entry.map { ($0.end ?? currentMinute).timeIntervalSince($0.start) } ?? 0)
    }

    /// Throws when a Time Entry from `start` to `end` (`nil`: running, lasts until now) cannot be stored next to the
    /// others; `entry` is the one being changed.
    private func checkInterval(from start: Date, to end: Date?, of entry: TimeEntry?, calendar: Calendar) throws {
        let now = currentMinute, lastMoment = end ?? now
        guard start <= now, lastMoment <= now else { throw TimeEntryEditError.inFuture }
        guard start < lastMoment || end == nil else { throw TimeEntryEditError.endNotAfterStart }
        guard start >= earliestStart(for: entry, calendar: calendar) else {
            throw TimeEntryEditError.tooEarly(earliest: calendar.earliestSelectableDay)
        }
        guard lastMoment.timeIntervalSince(start) <= longestDuration(for: entry) else { throw TimeEntryEditError.tooLong }
        let id = entry?.id ?? UUID()
        let overlapping = #Predicate<TimeEntry> { $0.start < lastMoment && ($0.end ?? now) > start && $0.id != id }
        if let conflict = fetchTimeEntries(overlapping, by: SortDescriptor(\.start), limit: 1).first {
            throw TimeEntryEditError.overlaps(ConflictingTimeEntry(
                id: conflict.id, activityDescription: conflict.activity?.descriptionText ?? "", start: conflict.start, end: conflict.end))
        }
    }

    /// An Activity disappears with its last Time Entry. Does not save.
    func deleteIfUnused(_ activity: Activity) {
        if activity.timeEntries.allSatisfy(\.isDeleted) { context.delete(activity) }
    }
}
