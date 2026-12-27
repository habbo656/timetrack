import Foundation

/// Where the Timeline's 24 clock hours have a moment, also on a Day the clocks change (ticket #96): the skipped hour
/// stays empty, the repeated one is there once and stands for both passes. `day` is the start of the Day.
extension Calendar {
    /// 14.5 for 2:30 PM; 24 for the end of the Day, the next Day's start. Moments outside the Day count as its limits.
    public func clockHours(of moment: Date, on day: Date) -> Double {
        guard moment < nextDay(after: day) else { return 24 }
        let moment = max(moment, day)
        return min((localSeconds(moment) - localMidnight(of: day)) / 3600, 24)
    }

    /// The moments the clock shows `hours`, the earliest first: two in the repeated hour, otherwise one. The skipped
    /// hour gives the moment of the change; hours outside the Day count as its limits.
    public func moments(atClockHours hours: Double, on day: Date) -> [Date] {
        let end = nextDay(after: day)
        guard hours < 24 else { return [end] }
        let local = localMidnight(of: day) + max(hours, 0) * 3600
        let offsets = Set([day, end].map(timeZone.secondsFromGMT))
        let candidates = offsets.map { (offset: $0, moment: Date(timeIntervalSinceReferenceDate: local - Double($0))) }
        let moments = candidates
            .filter { day <= $0.moment && $0.moment < end && timeZone.secondsFromGMT(for: $0.moment) == $0.offset }
            .map(\.moment).sorted()
        if !moments.isEmpty { return moments }
        let change = candidates.map(\.moment).min().flatMap(timeZone.nextDaylightSavingTimeTransition) ?? day
        return [min(max(change, day), end)]
    }

    /// Like `moments(atClockHours:on:)`, but in the repeated hour only the one on the same side of the change as
    /// `reference`, so that a drag does not jump to the other pass.
    public func moment(atClockHours hours: Double, on day: Date, sameSideAs reference: Date) -> Date {
        let moments = moments(atClockHours: hours, on: day), offset = timeZone.secondsFromGMT(for: reference)
        return moments.first { timeZone.secondsFromGMT(for: $0) == offset } ?? moments[0]
    }

    /// The clock hours from `start` to `end`, both on the Day. Where the clock shows an earlier time at the end than at
    /// the start, only those up to the change.
    public func clockRange(from start: Date, to end: Date, on day: Date) -> ClosedRange<Double> {
        let first = clockHours(of: start, on: day), last = clockHours(of: end, on: day)
        if first < last { return first...last }
        guard start < end, let change = timeZone.nextDaylightSavingTimeTransition(after: start), change <= end else { return first...first }
        return first...min(first + change.timeIntervalSince(start) / 3600, 24)
    }

    // MARK: Internals

    /// What the clock shows, as seconds since the reference date's midnight.
    private func localSeconds(_ moment: Date) -> Double {
        moment.timeIntervalSinceReferenceDate + Double(timeZone.secondsFromGMT(for: moment))
    }

    /// Also where the clocks skip midnight and the Day starts later.
    private func localMidnight(of day: Date) -> Double {
        (localSeconds(day) / 86400).rounded(.down) * 86400
    }
}
