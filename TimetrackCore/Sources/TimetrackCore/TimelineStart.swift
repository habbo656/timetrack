import Foundation

/// Where the Timeline opens (ticket #72): centred on the regular working hours, the Time Entries and the current time.
extension ProjectBook {
    /// In hours since the Day's start, like all times here.
    private static let regularWorkingHours = 7.0...17.0

    /// Kept visible around the current time where not everything fits, so that it is not at the very edge.
    private static let currentTimeMargin = 0.5

    /// The hour at the top of the Timeline when it shows `days` and has room for `visibleHours`. Where not everything
    /// fits, the current time comes first, then the regular working hours, then the Time Entries.
    public func timelineStart(days: [Date], visibleHours: Double, now: Date, calendar: Calendar) -> Double {
        var range = Self.regularWorkingHours
        for day in report(days: days, calendar: calendar, roundingGridMinutes: 1, runningUntil: now) {
            for segment in day.projects.flatMap(\.activities).flatMap(\.segments) {
                range = range.union(Self.hours(segment.start, since: day.day)...Self.hours(segment.end, since: day.day))
            }
        }
        let currentTime = days.first { calendar.isDate($0, inSameDayAs: now) }
            .map { Self.hours(now, since: calendar.startOfDay(for: $0)) }
        if let currentTime { range = range.union(currentTime...currentTime) }

        var start = (range.lowerBound + range.upperBound - visibleHours) / 2
        // The most important one comes last: it may move the others out of view again.
        start = Self.moved(start, toShow: Self.regularWorkingHours, visibleHours: visibleHours)
        if let currentTime {
            let margin = range.upperBound - range.lowerBound > visibleHours ? Self.currentTimeMargin : 0
            let surroundings = currentTime - margin...currentTime + margin
            start = Self.moved(start, toShow: surroundings, visibleHours: visibleHours)
        }
        return max(min(start, 24 - visibleHours), 0)
    }

    /// The start nearest to `start` that shows all of `range`, or nothing else where it does not fit.
    private static func moved(_ start: Double, toShow range: ClosedRange<Double>, visibleHours: Double) -> Double {
        let first = range.lowerBound, last = range.upperBound - visibleHours
        return min(max(start, min(first, last)), max(first, last))
    }

    private static func hours(_ moment: Date, since dayStart: Date) -> Double {
        moment.timeIntervalSince(dayStart) / 3600
    }
}

private extension ClosedRange {
    /// From the earlier start to the later end.
    func union(_ other: ClosedRange) -> ClosedRange {
        Swift.min(lowerBound, other.lowerBound)...Swift.max(upperBound, other.upperBound)
    }
}
