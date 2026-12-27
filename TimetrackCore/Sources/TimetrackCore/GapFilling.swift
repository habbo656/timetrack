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

/// Filling the gaps between Time Entries (ticket #49). Gaps of `gapLimitMinutes` or more, such as the lunch break, stay.
extension ProjectBook {
    /// What `fillGaps` would change, by time. A gap belongs to a Day when it starts and ends within it.
    public func gapFills(days: [Date], calendar: Calendar) -> [GapFill] {
        plannedFills(days: days, calendar: calendar).map(\.fill)
    }

    /// Fills the gaps within these Days in one save.
    public func fillGaps(days: [Date], calendar: Calendar) throws {
        // The Time Entry the last one was merged into, still the earlier neighbour of the next gap.
        var merged: (id: UUID, into: TimeEntry)?
        for (fill, planned, later) in plannedFills(days: days, calendar: calendar) {
            let earlier = merged?.id == planned.id ? merged!.into : planned
            if fill.merges {
                merged = (later.id, earlier)
                earlier.end = later.end
                remove(later)
            } else {
                earlier.end = fill.moment
                later.start = fill.moment
            }
        }
        try saveEdit()
    }

    private func plannedFills(days: [Date], calendar: Calendar) -> [(fill: GapFill, earlier: TimeEntry, later: TimeEntry)] {
        let days = Set(days.map(calendar.startOfDay)), limit = gapLimitMinutes
        guard let first = days.min(), let last = days.max() else { return [] }
        let entries = timeEntries(from: first, to: calendar.nextDay(after: last))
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
