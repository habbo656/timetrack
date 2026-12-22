import Foundation
import SwiftData

/// Monday first, as the Report's Week.
public enum Weekday: Int, CaseIterable, Hashable, Sendable {
    case monday, tuesday, wednesday, thursday, friday, saturday, sunday

    init(_ moment: Date, calendar: Calendar) {
        // Calendar's weekdays: 1 = Sunday … 7 = Saturday.
        self.init(rawValue: (calendar.component(.weekday, from: moment) + 5) % 7)!
    }
}

/// A period of Days Off as stored, both Days included. A Day is kept as its calendar date ("yyyymmdd" as a number),
/// not as a moment, so that it stays the same Day when the Mac changes its time zone.
@Model
final class StoredDaysOff {
    @Attribute(.unique) private(set) var id: UUID
    var firstDay: Int
    var lastDay: Int

    init(firstDay: Int, lastDay: Int) {
        id = UUID()
        self.firstDay = firstDay
        self.lastDay = lastDay
    }

    func contains(_ day: Int) -> Bool { (firstDay...lastDay).contains(day) }
}

/// A period of Days Off, e.g. a vacation; a single Day has the same `first` and `last`.
public struct DaysOff: Identifiable, Equatable, Sendable {
    public let id: UUID
    /// The first Day's start.
    public let first: Date
    /// The start of the last Day, which is included.
    public let last: Date
}

extension Calendar {
    /// The Day containing `moment` as the number "yyyymmdd"; later Days have larger numbers.
    func dayNumber(_ moment: Date) -> Int {
        let parts = dateComponents([.year, .month, .day], from: moment)
        return parts.year! * 10_000 + parts.month! * 100 + parts.day!
    }

    /// The start of the Day with this number.
    func day(number: Int) -> Date {
        let parts = DateComponents(year: number / 10_000, month: number / 100 % 100, day: number % 100)
        return startOfDay(for: date(from: parts)!)
    }
}

extension ProjectBook {
    // MARK: Target Hours

    /// By `Weekday.rawValue`: Monday to Friday 8 h, the weekend none (spec #5).
    private static let defaultTargetMinutes = [480, 480, 480, 480, 480, 0, 0]

    private var targetMinutesByWeekday: [Int] {
        storedSettings?.targetMinutes ?? Self.defaultTargetMinutes
    }

    /// The Target Hours of a weekday, in minutes.
    public func targetMinutes(for weekday: Weekday) -> Int {
        targetMinutesByWeekday[weekday.rawValue]
    }

    /// Limited to 0 to 24 hours.
    public func setTargetMinutes(_ minutes: Int, for weekday: Weekday) throws {
        var targets = targetMinutesByWeekday
        targets[weekday.rawValue] = min(max(minutes, 0), 24 * 60)
        settingsForChange.targetMinutes = targets
        try save()
    }

    // MARK: Days Off

    var storedDaysOff: [StoredDaysOff] {
        (try? context.fetch(FetchDescriptor<StoredDaysOff>(sortBy: [SortDescriptor(\.firstDay), SortDescriptor(\.lastDay)]))) ?? []
    }

    /// The periods of Days Off by date. They may overlap: a holiday within a vacation stays when the vacation is removed.
    public func daysOff(calendar: Calendar) -> [DaysOff] {
        storedDaysOff.map { DaysOff(id: $0.id, first: calendar.day(number: $0.firstDay), last: calendar.day(number: $0.lastDay)) }
    }

    public func isDayOff(_ moment: Date, calendar: Calendar) -> Bool {
        let day = calendar.dayNumber(moment)
        return storedDaysOff.contains { $0.contains(day) }
    }

    /// Makes every Day between the two moments a Day Off, both included and in either order. A period that is
    /// already listed is not added again.
    public func addDaysOff(from: Date, to: Date, calendar: Calendar) throws {
        let (first, last) = Self.period(from, to, calendar: calendar)
        guard !storedDaysOff.contains(where: { $0.firstDay == first && $0.lastDay == last }) else { return }
        context.insert(StoredDaysOff(firstDay: first, lastDay: last))
        try save()
    }

    /// Changes a period's Days; it replaces another period with exactly these Days.
    public func changeDaysOff(_ id: UUID, from: Date, to: Date, calendar: Calendar) throws {
        let stored = storedDaysOff
        guard let period = stored.first(where: { $0.id == id }) else { return }
        let (first, last) = Self.period(from, to, calendar: calendar)
        for other in stored where other.id != id && other.firstDay == first && other.lastDay == last {
            context.delete(other)
        }
        period.firstDay = first
        period.lastDay = last
        try save()
    }

    /// Removes the whole period.
    public func removeDaysOff(_ id: UUID) throws {
        guard let period = storedDaysOff.first(where: { $0.id == id }) else { return }
        context.delete(period)
        try save()
    }

    private static func period(_ from: Date, _ to: Date, calendar: Calendar) -> (first: Int, last: Int) {
        (calendar.dayNumber(min(from, to)), calendar.dayNumber(max(from, to)))
    }

    // MARK: Overtime Balance

    /// The start of the first Day the Overtime Balance counts; until the user chooses one, the Day of the first
    /// Time Entry (today without any).
    public func overtimeStartDate(calendar: Calendar) -> Date {
        if let day = storedSettings?.overtimeStartDay { return calendar.day(number: day) }
        return calendar.startOfDay(for: timeEntries.first?.start ?? clock())
    }

    public func setOvertimeStartDate(_ moment: Date, calendar: Calendar) throws {
        settingsForChange.overtimeStartDay = calendar.dayNumber(moment)
        try save()
    }

    /// The sum of tracked time (rounded per Project and Day, as in the Report) minus Target Hours over all Days from the
    /// start date to the Day containing `moment`, which counts with its full Target Hours. The running Time Entry
    /// counts up to `moment`.
    public func overtimeBalanceMinutes(calendar: Calendar, roundingGridMinutes: Int, asOf moment: Date) -> Int {
        let start = overtimeStartDate(calendar: calendar)
        guard start <= moment else { return 0 }
        let end = Self.nextDay(after: calendar.startOfDay(for: moment), calendar: calendar)

        let targets = targetMinutesByWeekday
        let daysOff = storedDaysOff
        let target = sequence(first: start) { Self.nextDay(after: $0, calendar: calendar) }
            .prefix { $0 < end }
            .reduce(0) { sum, day in
                let number = calendar.dayNumber(day)
                if daysOff.contains(where: { $0.contains(number) }) { return sum }
                return sum + targets[Weekday(day, calendar: calendar).rawValue]
            }

        // One pass over the Time Entries instead of one Report per Day: the start date may be years ago.
        struct ProjectDay: Hashable {
            let day: Date
            let project: UUID?
        }
        var tracked: [ProjectDay: Int] = [:]
        for entry in timeEntries {
            guard let activity = entry.activity else { continue }
            let entryEnd = min(entry.end ?? moment, end)
            var segmentStart = max(entry.start, start)
            while segmentStart < entryEnd {
                let day = calendar.startOfDay(for: segmentStart)
                let segment = ReportSegment(timeEntry: entry, start: segmentStart,
                                            end: min(entryEnd, Self.nextDay(after: day, calendar: calendar)))
                tracked[ProjectDay(day: day, project: activity.project?.id), default: 0] += segment.minutes
                segmentStart = segment.end
            }
        }
        return tracked.values.reduce(0) { $0 + Self.rounded($1, toGrid: roundingGridMinutes) } - target
    }

    /// The start of the Day after the one starting at `day`.
    private static func nextDay(after day: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: day)!)
    }
}
