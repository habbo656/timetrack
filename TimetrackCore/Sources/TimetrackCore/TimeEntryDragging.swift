import Foundation

/// The end of a Time Entry a drag changes.
public enum TimeEntryEdge: Sendable {
    case start, end
}

/// Where drag & drop in the Timeline puts Time Entries (ticket #2). Dragged times snap to the quarter hour, to the
/// neighbouring Time Entries and to the current time; the results never overlap another Time Entry, reach into the
/// future, start too early or get too long (`maximumDuration`). Nothing is changed here.
extension ProjectBook {
    /// A Time Entry does not get shorter by dragging, nor is a new one created shorter where there is room.
    static let shortestDrag: TimeInterval = 15 * 60

    /// The time an edge gets when it is dragged to `moment`, at most up to the neighbour, the current time or the longest duration.
    /// The running Time Entry has only a start to drag.
    public func draggedTime(of edge: TimeEntryEdge, of entry: TimeEntry, to moment: Date,
                            calendar: Calendar = Calendar(identifier: .gregorian)) -> Date {
        let now = currentMinute, end = entry.end ?? max(now, entry.start)
        let longest = longestDuration(for: entry)
        let shortest = min(Self.shortestDrag, end.timeIntervalSince(entry.start))
        switch edge {
        case .start:
            let previousEnd = lastEnd(upTo: entry.start, without: entry) ?? .distantPast
            let earliest = max(previousEnd, earliestStart(for: entry, calendar: calendar), end.addingTimeInterval(-longest))
            return Self.snap(moment, within: earliest...end.addingTimeInterval(-shortest), to: [earliest, entry.start])
        case .end:
            let nextStart = firstStart(from: end, without: entry) ?? .distantFuture
            // The end may lie after the current time when the clock went back.
            let latest = max(min(nextStart, now, entry.start.addingTimeInterval(longest)), end)
            return Self.snap(moment, within: entry.start.addingTimeInterval(shortest)...latest, to: [latest, end])
        }
    }

    /// Not the running Time Entry, nor one spanning midnight.
    public func canMove(_ entry: TimeEntry, calendar: Calendar) -> Bool {
        guard let end = entry.end else { return false }
        return end <= calendar.nextDay(after: calendar.startOfDay(for: entry.start))
    }

    /// Where a Time Entry that `canMove` goes when its start is dragged to `moment` on the Day containing `day`: into the
    /// free space its middle is over, within that Day. Stays at `last`, its place so far during the drag, where it does not fit.
    public func movedInterval(of entry: TimeEntry, toStart moment: Date, on day: Date, last: DateInterval,
                              calendar: Calendar) -> DateInterval {
        guard let end = entry.end else { return last }
        let duration = end.timeIntervalSince(entry.start), dayStart = calendar.startOfDay(for: day)
        let moment = max(min(moment, calendar.nextDay(after: dayStart).addingTimeInterval(-duration)), dayStart)
        guard let space = freeSpace(at: moment.addingTimeInterval(duration / 2), without: entry, calendar: calendar),
              space.duration >= duration else { return last }
        let latest = space.end.addingTimeInterval(-duration)
        let start = Self.snap(moment, within: space.start...latest, to: [space.start, latest, entry.start])
        return DateInterval(start: start, duration: duration)
    }

    /// The range for a new Time Entry dragged from `anchor` to `moment`, in either direction, within the free space
    /// around `anchor` on its Day. `nil` where time is already tracked and in the future.
    public func newInterval(from anchor: Date, to moment: Date, calendar: Calendar) -> DateInterval? {
        guard let space = freeSpace(at: anchor, calendar: calendar) else { return nil }
        let first = Self.snap(anchor, within: space.start...space.end, to: [space.start, space.end])
        // The Day on which the clocks go back is longer than a Time Entry may be.
        let earliest = max(space.start, first.addingTimeInterval(-Self.maximumDuration))
        let latest = min(space.end, first.addingTimeInterval(Self.maximumDuration))
        let second = Self.snap(moment, within: earliest...latest, to: [earliest, latest])
        var start = min(first, second), end = max(first, second)
        if end.timeIntervalSince(start) < Self.shortestDrag {
            // Grows in the direction of the drag, and the other way where there is no room.
            if moment >= anchor {
                end = min(start.addingTimeInterval(Self.shortestDrag), space.end)
                start = max(end.addingTimeInterval(-Self.shortestDrag), space.start)
            } else {
                start = max(end.addingTimeInterval(-Self.shortestDrag), space.start)
                end = min(start.addingTimeInterval(Self.shortestDrag), space.end)
            }
        }
        return DateInterval(start: start, end: end)
    }

    // MARK: Internals

    /// The untracked time around `moment` on its Day, up to the neighbouring Time Entries and the current time;
    /// `nil` also on a Day that is too early.
    private func freeSpace(at moment: Date, without entry: TimeEntry? = nil, calendar: Calendar) -> DateInterval? {
        let day = calendar.startOfDay(for: moment), dayEnd = calendar.nextDay(after: day)
        let start = max(day, earliestStart(for: entry, calendar: calendar))
        guard start < dayEnd else { return nil }
        return freeSpace(at: moment, without: entry)?.intersection(with: DateInterval(start: start, end: dayEnd))
    }

    /// The nearest quarter hour or one of `moments` within `range`, which contains at least one of them.
    static func snap(_ moment: Date, within range: ClosedRange<Date> = .distantPast ... .distantFuture, to moments: [Date]) -> Date {
        let moment = min(max(moment, range.lowerBound), range.upperBound)
        let quarter = step(ofMinutes: 15, before: moment)
        return (moments + [quarter, quarter.addingTimeInterval(15 * 60)])
            .filter(range.contains)
            .min { abs($0.timeIntervalSince(moment)) < abs($1.timeIntervalSince(moment)) } ?? moment
    }
}
