import Foundation

/// A period of Days Off as a bar across consecutive visible Days, like an all-day event in a calendar.
public struct DaysOffBar: Identifiable, Equatable, Sendable {
    public var id: UUID { period.id }
    public let period: DaysOffPeriod
    /// The positions of the first and last Day it covers among the visible Days.
    public let columns: ClosedRange<Int>
    /// Overlapping bars are stacked in lanes, 0 on top.
    public let lane: Int
    /// The period has Days before or after the bar that are not visible.
    public let continuesBefore: Bool
    public let continuesAfter: Bool
}

extension ProjectBook {
    /// The periods of Days Off that touch these Days, one bar each. `days` is in order; `nil` is an empty place, as
    /// before the first Day of a month.
    public func daysOffBars(on days: [Date?], calendar: Calendar) -> [DaysOffBar] {
        // The last column taken in each lane.
        var lanes: [Int] = []
        // By first Day, the longer period on top.
        let periods = daysOff(calendar: calendar).sorted { ($0.first, $1.last) < ($1.first, $0.last) }
        return periods.compactMap { period in
            let covered = days.indices.filter { index in days[index].map { period.first <= $0 && $0 <= period.last } ?? false }
            guard let first = covered.first, let last = covered.last, let firstDay = days[first], let lastDay = days[last] else { return nil }
            let lane = lanes.firstIndex { $0 < first } ?? lanes.count
            if lane == lanes.count { lanes.append(last) } else { lanes[lane] = last }
            return DaysOffBar(period: period, columns: first...last, lane: lane,
                              continuesBefore: period.first < firstDay, continuesAfter: lastDay < period.last)
        }
    }
}
