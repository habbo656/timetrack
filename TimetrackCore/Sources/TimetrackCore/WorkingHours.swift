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

    init(id: UUID = UUID(), firstDay: Int, lastDay: Int) {
        self.id = id
        self.firstDay = firstDay
        self.lastDay = lastDay
    }

    func contains(_ day: Int) -> Bool { (firstDay...lastDay).contains(day) }
}

/// A period of Days Off, e.g. a vacation; a single Day has the same `first` and `last`.
public struct DaysOffPeriod: Identifiable, Equatable, Sendable {
    public let id: UUID
    /// The first Day's start.
    public let first: Date
    /// The start of the last Day, which is included.
    public let last: Date
}

/// Why Days Off are refused; nothing changes.
public enum DaysOffError: Error, Equatable, Sendable {
    /// They start before `Calendar.earliestSelectableDay`, which it carries.
    case tooEarly(earliest: Date)
}

/// Target Hours as the user enters them.
public struct TargetHoursPeriod: Equatable, Sendable {
    /// The start of the first Day they are valid on; `nil` when valid for all Days before the first change.
    public let validFrom: Date?
    public let weekMinutes: Int
    /// The weekdays above 0.
    public let workingDays: Set<Weekday>

    public init(validFrom: Date?, weekMinutes: Int, workingDays: Set<Weekday>) {
        self.validFrom = validFrom
        self.weekMinutes = weekMinutes
        self.workingDays = workingDays
    }

    init(validFrom: Date?, minutesByWeekday: [Int]) {
        self.init(validFrom: validFrom, weekMinutes: minutesByWeekday.reduce(0, +),
                  workingDays: Set(Weekday.allCases.filter { minutesByWeekday[$0.rawValue] > 0 }))
    }
}

/// Why Target Hours are refused.
public enum TargetHoursError: Error, Equatable, Sendable {
    case negative
    /// Hours above 0 need a working day.
    case noWorkingDay
    /// A Day would get more than 24 hours.
    case moreThanADay
}

/// Where the Overtime Balance starts.
public struct OvertimeStart: Equatable, Sendable {
    /// The start of the first Day that counts.
    public let date: Date
    /// The balance at the start of that Day; exact to the minute, never rounded.
    public let openingBalanceMinutes: Int

    public init(date: Date, openingBalanceMinutes: Int) {
        self.date = date
        self.openingBalanceMinutes = openingBalanceMinutes
    }
}

/// Why an `OvertimeStart` is refused.
public enum OvertimeStartError: Error, Equatable, Sendable {
    /// Not among `ProjectBook.selectableOvertimeStartDates`.
    case outOfRange
}

/// Target Hours as stored, in force from their first Day until the next ones. A Day is kept as in `StoredDaysOff`.
/// For all Days before the first of them, `StoredSettings.targetMinutes` is valid.
@Model
final class StoredTargetHours {
    var validFromDay: Int
    /// By `Weekday.rawValue`.
    var minutesByWeekday: [Int]

    init(validFromDay: Int, minutesByWeekday: [Int]) {
        self.validFromDay = validFromDay
        self.minutesByWeekday = minutesByWeekday
    }
}

/// The Target Hours and Days Off in force, read from the store once for a query over many Days.
struct TargetHours {
    let calendar: Calendar
    /// By `Weekday.rawValue`, for the Days before the first of `periods`.
    let initialMinutes: [Int]
    /// By date.
    let periods: [StoredTargetHours]
    let daysOff: [StoredDaysOff]

    func isDayOff(_ moment: Date) -> Bool {
        let day = calendar.dayNumber(moment)
        return daysOff.contains { $0.contains(day) }
    }

    /// 0 on a Day Off.
    func minutes(on moment: Date) -> Int {
        guard !isDayOff(moment) else { return 0 }
        let day = calendar.dayNumber(moment)
        let minutes = periods.last { $0.validFromDay <= day }?.minutesByWeekday ?? initialMinutes
        return minutes[Weekday(moment, calendar: calendar).rawValue]
    }
}

extension Calendar {
    /// The first Day that can be chosen as a date, also of Time Entries and Days Off: it keeps a mistyped year from making
    /// the Overtime Balance count centuries of Days.
    public var earliestSelectableDay: Date { date(from: DateComponents(year: 2000))! }

    /// The start of the Day after the one starting at `day`; not always midnight, where the clocks skip it.
    public func nextDay(after day: Date) -> Date {
        startOfDay(for: date(byAdding: .day, value: 1, to: day)!)
    }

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

    /// Valid before the first stored "valid from" date; the user's own values from before there were such dates.
    private var initialTargetMinutes: [Int] {
        storedSettings?.targetMinutes ?? Self.defaultTargetMinutes
    }

    private var storedTargetHours: [StoredTargetHours] {
        fetch(FetchDescriptor<StoredTargetHours>(sortBy: [SortDescriptor(\.validFromDay)]))
    }

    func targetHours(calendar: Calendar) -> TargetHours {
        TargetHours(calendar: calendar, initialMinutes: initialTargetMinutes, periods: storedTargetHours, daysOff: storedDaysOff)
    }

    /// The Target Hours valid today.
    public func currentTargetHours(calendar: Calendar) -> TargetHoursPeriod {
        let today = calendar.dayNumber(clock())
        return storedTargetHours.last { $0.validFromDay <= today }.map { Self.period($0, calendar: calendar) }
            ?? TargetHoursPeriod(validFrom: nil, minutesByWeekday: initialTargetMinutes)
    }

    /// The change on a later Day; there is at most one.
    public func plannedTargetHours(calendar: Calendar) -> TargetHoursPeriod? {
        storedPlannedTargetHours(calendar: calendar).first.map { Self.period($0, calendar: calendar) }
    }

    public func removePlannedTargetHours(calendar: Calendar) throws {
        for planned in storedPlannedTargetHours(calendar: calendar) { context.delete(planned) }
        try save()
    }

    private func storedPlannedTargetHours(calendar: Calendar) -> [StoredTargetHours] {
        let today = calendar.dayNumber(clock())
        return storedTargetHours.filter { $0.validFromDay > today }
    }

    /// What `setTargetHours` with this date replaces, by date.
    public func targetHoursReplaced(from validFrom: Date, calendar: Calendar) -> [TargetHoursPeriod] {
        storedTargetHoursReplaced(from: validFrom, calendar: calendar).map { Self.period($0, calendar: calendar) }
    }

    private func storedTargetHoursReplaced(from validFrom: Date, calendar: Calendar) -> [StoredTargetHours] {
        let day = calendar.dayNumber(validFrom), today = calendar.dayNumber(clock())
        return storedTargetHours.filter { $0.validFromDay >= day || (day > today && $0.validFromDay > today) }
    }

    private static func period(_ stored: StoredTargetHours, calendar: Calendar) -> TargetHoursPeriod {
        TargetHoursPeriod(validFrom: calendar.day(number: stored.validFromDay), minutesByWeekday: stored.minutesByWeekday)
    }

    /// Why these cannot be Target Hours; `nil` when they can.
    public static func targetHoursError(weekMinutes: Int, workingDays: Set<Weekday>) -> TargetHoursError? {
        if weekMinutes < 0 { return .negative }
        if weekMinutes > 0, workingDays.isEmpty { return .noWorkingDay }
        return weekMinutes > workingDays.count * 24 * 60 ? .moreThanADay : nil
    }

    /// Spreads the hours evenly over the working days, from the Day containing `validFrom` on. Replaces the Target Hours
    /// with the same or a later date, and a planned change by a new one, also when that is later.
    public func setTargetHours(weekMinutes: Int, workingDays: Set<Weekday>, validFrom: Date, calendar: Calendar) throws {
        if let error = Self.targetHoursError(weekMinutes: weekMinutes, workingDays: workingDays) { throw error }
        for replaced in storedTargetHoursReplaced(from: validFrom, calendar: calendar) { context.delete(replaced) }
        context.insert(StoredTargetHours(validFromDay: calendar.dayNumber(validFrom),
                                         minutesByWeekday: Self.spread(weekMinutes, over: workingDays)))
        try save()
    }

    /// Whole minutes by `Weekday.rawValue`; leftover ones go to the first working days, so the sum is exact.
    private static func spread(_ weekMinutes: Int, over workingDays: Set<Weekday>) -> [Int] {
        var minutes = Weekday.allCases.map { _ in 0 }
        for (index, weekday) in Weekday.allCases.filter(workingDays.contains).enumerated() {
            let (share, leftover) = weekMinutes.quotientAndRemainder(dividingBy: workingDays.count)
            minutes[weekday.rawValue] = share + (index < leftover ? 1 : 0)
        }
        return minutes
    }

    // MARK: Days Off

    var storedDaysOff: [StoredDaysOff] {
        fetch(FetchDescriptor<StoredDaysOff>(sortBy: [SortDescriptor(\.firstDay), SortDescriptor(\.lastDay)]))
    }

    /// The periods of Days Off by date. They may overlap: a holiday within a vacation stays when the vacation is removed.
    public func daysOff(calendar: Calendar) -> [DaysOffPeriod] {
        storedDaysOff.map {
            DaysOffPeriod(id: $0.id, first: calendar.day(number: $0.firstDay), last: calendar.day(number: $0.lastDay))
        }
    }

    public func isDayOff(_ moment: Date, calendar: Calendar) -> Bool {
        targetHours(calendar: calendar).isDayOff(moment)
    }

    /// Makes every Day between the two moments a Day Off, both included and in either order. A period that is
    /// already listed is not added again.
    public func addDaysOff(from: Date, to: Date, calendar: Calendar) throws {
        let (first, last) = try Self.period(from, to, replacing: nil, calendar: calendar)
        guard !storedDaysOff.contains(where: { $0.firstDay == first && $0.lastDay == last }) else { return }
        context.insert(StoredDaysOff(firstDay: first, lastDay: last))
        try save()
    }

    /// Changes a period's Days; it replaces another period with exactly these Days.
    public func changeDaysOff(_ id: UUID, from: Date, to: Date, calendar: Calendar) throws {
        let stored = storedDaysOff
        guard let period = stored.first(where: { $0.id == id }) else { return }
        let (first, last) = try Self.period(from, to, replacing: period, calendar: calendar)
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

    /// Throws when the period starts too early; one stored with an earlier Day may keep it.
    private static func period(_ from: Date, _ to: Date, replacing stored: StoredDaysOff?,
                               calendar: Calendar) throws -> (first: Int, last: Int) {
        let first = calendar.dayNumber(min(from, to)), earliest = calendar.earliestSelectableDay
        guard first >= min(calendar.dayNumber(earliest), stored?.firstDay ?? .max) else {
            throw DaysOffError.tooEarly(earliest: earliest)
        }
        return (first, calendar.dayNumber(max(from, to)))
    }

    // MARK: Overtime Balance

    /// The start date with its Opening Balance; until the user sets them, the Day of the first Time Entry (today without
    /// any) and 0.
    public func overtimeStart(calendar: Calendar) -> OvertimeStart {
        let settings = storedSettings
        let date = settings?.overtimeStartDay.map(calendar.day(number:))
            ?? calendar.startOfDay(for: firstTimeEntry?.start ?? clock())
        return OvertimeStart(date: date, openingBalanceMinutes: settings?.openingBalanceMinutes ?? 0)
    }

    /// The Days that can be set as start date: up to today.
    public func selectableOvertimeStartDates(calendar: Calendar) -> ClosedRange<Date> {
        calendar.earliestSelectableDay...calendar.startOfDay(for: clock())
    }

    /// Replaces the start date and its Opening Balance.
    public func setOvertimeStart(_ moment: Date, openingBalanceMinutes: Int, calendar: Calendar) throws {
        guard selectableOvertimeStartDates(calendar: calendar).contains(calendar.startOfDay(for: moment)) else {
            throw OvertimeStartError.outOfRange
        }
        let settings = settingsForChange
        settings.overtimeStartDay = calendar.dayNumber(moment)
        settings.openingBalanceMinutes = openingBalanceMinutes
        try save()
    }

    /// The Opening Balance plus the sum of tracked time (rounded per Project and Day, as in the Report) minus Target Hours
    /// over all Days from the start date to the Day containing `moment`, which counts with its full Target Hours. The
    /// running Time Entry counts up to `moment`. 0 until a start date in the future.
    public func overtimeBalanceMinutes(calendar: Calendar, roundingGridMinutes: Int, asOf moment: Date) -> Int {
        let overtimeStart = overtimeStart(calendar: calendar)
        let start = overtimeStart.date
        guard start <= moment else { return 0 }
        let end = calendar.nextDay(after: calendar.startOfDay(for: moment))

        let targetHours = targetHours(calendar: calendar)
        let target = sequence(first: start) { calendar.nextDay(after: $0) }
            .prefix { $0 < end }
            .reduce(0) { $0 + targetHours.minutes(on: $1) }

        // One pass over the Time Entries instead of one Report per Day: the start date may be years ago.
        struct ProjectDay: Hashable {
            let day: Date
            let project: UUID?
        }
        var tracked: [ProjectDay: Int] = [:]
        let index = historyIndex
        // Sorted, so that the Day is looked up in the calendar only when it changes.
        var day = DateInterval(start: start, end: calendar.nextDay(after: start))
        for entry in index.entries.values.sorted(by: { $0.start < $1.start }) {
            guard let activityID = entry.activityID, let project = index.projects[activityID] else { continue }
            let entryEnd = min(entry.end ?? moment, end)
            var segmentStart = max(entry.start, start)
            while segmentStart < entryEnd {
                if segmentStart < day.start || segmentStart >= day.end {
                    let dayStart = calendar.startOfDay(for: segmentStart)
                    day = DateInterval(start: dayStart, end: calendar.nextDay(after: dayStart))
                }
                let segmentEnd = min(entryEnd, day.end)
                tracked[ProjectDay(day: day.start, project: project), default: 0]
                    += ReportSegment.minutes(from: segmentStart, to: segmentEnd)
                segmentStart = segmentEnd
            }
        }
        return tracked.values.reduce(overtimeStart.openingBalanceMinutes) { $0 + Self.rounded($1, toGrid: roundingGridMinutes) } - target
    }
}
