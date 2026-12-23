import Foundation
import SwiftData

/// One change filling gaps makes between two neighbouring Time Entries: they meet in the middle of the gap or, when both
/// belong to the same Activity, become one.
public struct GapFill: Identifiable, Equatable, Sendable {
    /// The later Time Entry's id.
    public let id: UUID
    /// The gap; empty for two Time Entries of the same Activity that already touch.
    public let start: Date
    public let end: Date
    /// Where the Time Entries meet, to the minute; the extra minute of an odd gap goes to the earlier one.
    public let moment: Date
    /// As typed in the Input Line, e.g. "Checkout API @Acme".
    public let earlierActivity: String
    public let laterActivity: String
    /// Both belong to the same Activity and become one Time Entry.
    public let merges: Bool

    public var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
}

/// What `ProjectBook.undo` needs to take back one `fillGaps`; kept in memory only.
public struct GapFillUndo {
    struct State {
        let id: UUID
        let start: Date
        let end: Date?

        init(_ entry: TimeEntry) {
            id = entry.id
            start = entry.start
            end = entry.end
        }
    }

    /// A changed Time Entry and what it was made from: itself, then those merged into it.
    struct Change {
        let after: State
        let before: [State]
    }

    let changes: [Change]
}

public enum GapFillUndoError: Error, Equatable, Sendable {
    /// A Time Entry was changed or deleted since the gaps were filled; nothing changes.
    case changedSince
}

/// Filling the gaps between Time Entries (ticket #49). Gaps of `gapLimitMinutes` or more, such as the lunch break, stay.
extension ProjectBook {
    /// What `fillGaps` would change, by time. A gap belongs to a Day when it starts and ends within it.
    public func gapFills(days: [Date], calendar: Calendar) -> [GapFill] {
        plannedFills(days: days, calendar: calendar).map(\.fill)
    }

    /// Fills the gaps within these Days in one save.
    public func fillGaps(days: [Date], calendar: Calendar) throws -> GapFillUndo {
        var changed: [(entry: TimeEntry, before: [GapFillUndo.State])] = []
        for (fill, earlier, later) in plannedFills(days: days, calendar: calendar) {
            // The earlier one may be part of the last change already, or merged into it.
            if changed.last?.before.last?.id != earlier.id { changed.append((earlier, [.init(earlier)])) }
            let last = changed.count - 1
            if fill.merges {
                changed[last].before.append(.init(later))
                changed[last].entry.end = later.end
                remove(later)
            } else {
                changed.append((later, [.init(later)]))
                changed[last].entry.end = fill.moment
                later.start = fill.moment
            }
        }
        let undo = GapFillUndo(changes: changed.map { .init(after: .init($0.entry), before: $0.before) })
        try saveEdit()
        return undo
    }

    /// Restores the Time Entries as they were before `fillGaps`. One that was running then keeps the end it got since,
    /// or is discarded when it ended within the minute it started, as in `endRunningTimeEntry`.
    public func undo(_ undo: GapFillUndo) throws {
        let changes = try undo.changes.map { change in
            guard let entry = timeEntry(change.after.id), let activity = entry.activity, entry.start == change.after.start,
                  change.after.end == nil || entry.end == change.after.end,
                  let last = change.before.last, entry.end.map({ $0 >= last.start }) ?? true
            else { throw GapFillUndoError.changedSince }
            return (entry: entry, activity: activity, before: change.before, end: change.after.end == nil ? entry.end : last.end)
        }
        for (entry, activity, before, end) in changes {
            let isLastDiscarded = end == before.last?.start
            if before.count == 1, isLastDiscarded {
                remove(entry)
                continue
            }
            entry.start = before[0].start
            entry.end = before.count == 1 ? end : before[0].end
            for (index, state) in before.enumerated().dropFirst() where !(isLastDiscarded && index == before.count - 1) {
                let restored = TimeEntry(id: state.id, activity: activity, start: state.start)
                restored.end = index == before.count - 1 ? end : state.end
                context.insert(restored)
            }
        }
        try saveEdit()
    }

    private func plannedFills(days: [Date], calendar: Calendar) -> [(fill: GapFill, earlier: TimeEntry, later: TimeEntry)] {
        let days = Set(days.map(calendar.startOfDay)), limit = gapLimitMinutes, entries = timeEntries
        return zip(entries, entries.dropFirst()).compactMap { earlier, later in
            guard let start = earlier.end, start <= later.start, let earlierActivity = earlier.activity, let laterActivity = later.activity
            else { return nil }
            let day = calendar.startOfDay(for: start), minutes = Int(later.start.timeIntervalSince(start) / 60)
            // A Time Entry ending at midnight belongs to the Day before.
            guard days.contains(day), start > day, later.start < calendar.nextDay(after: day) else { return nil }
            let merges = earlierActivity.id == laterActivity.id
            guard minutes == 0 ? merges : minutes < limit else { return nil }
            let fill = GapFill(id: later.id, start: start, end: later.start,
                               moment: start.addingTimeInterval(Double((minutes + 1) / 2 * 60)),
                               earlierActivity: inputText(for: earlierActivity), laterActivity: inputText(for: laterActivity), merges: merges)
            return (fill, earlier, later)
        }
    }

    // MARK: Settings

    /// Shorter gaps are filled; those of this length or more stay (default 15).
    public var gapLimitMinutes: Int {
        storedSettings?.gapLimitMinutes ?? 15
    }

    public func setGapLimitMinutes(_ minutes: Int) throws {
        settingsForChange.gapLimitMinutes = max(minutes, 1)
        try save()
    }
}
