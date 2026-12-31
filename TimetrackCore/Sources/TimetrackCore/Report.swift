import Foundation

/// The kind of period a Report shows.
public enum ReportPeriod: String, CaseIterable, Identifiable, Sendable {
    case day, week, month
    public var id: Self { self }
}

/// The part of one Time Entry on one Day: a Time Entry crossing midnight yields one segment per Day,
/// split at midnight for reporting only (spec #5). Unrounded.
public struct ReportSegment: Identifiable {
    public let timeEntry: TimeEntry
    public let start: Date
    /// The Time Entry's end, cut at midnight; for the running one the moment the Report counts up to.
    public let end: Date
    /// Still grows. The running Time Entry's part on an earlier Day does not: it ended at midnight.
    public let isRunning: Bool
    public var minutes: Int { Self.minutes(from: start, to: end) }
    static func minutes(from start: Date, to end: Date) -> Int { Int((end.timeIntervalSince(start) / 60).rounded()) }
    /// The Time Entry's id and the segment's start: unique within a Report.
    public var id: String { "\(timeEntry.id.uuidString)-\(start.timeIntervalSinceReferenceDate)" }
}

/// One Activity's segments on one Day, by start; unrounded.
public struct ReportActivity: Identifiable {
    public let activity: Activity
    public let segments: [ReportSegment]
    public var id: UUID { activity.id }
    public var minutes: Int { segments.reduce(0) { $0 + $1.minutes } }

    /// Longest first, equally long ones by description.
    static func isListed(_ lhs: ReportActivity, before rhs: ReportActivity) -> Bool {
        let left = lhs.minutes, right = rhs.minutes
        return left == right ? lhs.activity.descriptionText < rhs.activity.descriptionText : left > right
    }
}

/// One Project (or No Project) on one Day.
public struct ReportProject {
    /// `nil`: No Project.
    public let project: Project?
    /// Longest first; equally long ones by description.
    public let activities: [ReportActivity]
    /// The unrounded sum of the Activities.
    public var minutes: Int { activities.reduce(0) { $0 + $1.minutes } }
    /// `minutes` to the nearest step of the rounding grid, halves rounded up.
    public let roundedMinutes: Int
    /// The part of the Day's tracked time (`ReportDay.trackedMinutes`) this Project takes, 0...1; 0 while the Day has none.
    /// The Month view's Project share bars.
    public internal(set) var share: Double = 0
    /// `nil`: none yet.
    public let summary: ProjectSummary?
}

/// One local calendar Day of a Report.
public struct ReportDay {
    /// The Day's start.
    public let day: Date
    /// By name, No Project last.
    public let projects: [ReportProject]
    /// The sum of the rounded Project durations (spec #5).
    public var trackedMinutes: Int { projects.reduce(0) { $0 + $1.roundedMinutes } }
    public let isDayOff: Bool
    /// The Day's Target Hours in minutes; 0 on a Day Off.
    public let targetMinutes: Int
}

private extension Project {
    /// By name, No Project (`nil`) last.
    static func isListed(_ lhs: Project?, before rhs: Project?) -> Bool {
        switch (lhs, rhs) {
        case let (l?, r?): l.name.localizedStandardCompare(r.name) == .orderedAscending
        case (nil, _): false
        case (_, nil): true
        }
    }
}

/// One Project (or No Project) over all Days of a Report.
public struct ProjectTotal {
    /// `nil`: No Project.
    public let project: Project?
    /// The sum of the Project's rounded times per Day, so that all totals add up to the Days' `trackedMinutes`.
    public let minutes: Int
    /// The part of the Days' tracked time this Project takes, 0...1; 0 while they have none.
    public let share: Double
}

extension [ReportDay] {
    /// The Projects with tracked time on any of these Days, longest first; equally long ones by name, No Project last.
    public var projectTotals: [ProjectTotal] {
        let tracked = reduce(0) { $0 + $1.trackedMinutes }
        return Dictionary(grouping: flatMap(\.projects)) { $0.project?.id }.values
            .map { days in
                let minutes = days.reduce(0) { $0 + $1.roundedMinutes }
                return ProjectTotal(project: days[0].project, minutes: minutes,
                                    share: tracked > 0 ? Double(minutes) / Double(tracked) : 0)
            }
            .sorted { $0.minutes == $1.minutes ? Project.isListed($0.project, before: $1.project) : $0.minutes > $1.minutes }
    }
}

extension ProjectBook {
    /// The rounding grids offered, in minutes.
    public nonisolated static let roundingGrids = [1, 5, 6, 10, 15, 30, 60]

    /// The Days containing `days`, each with its Time Entries grouped by Project, then Activity. The running Time Entry
    /// counts up to `runningUntil` (the moment the Report was opened or refreshed), per-Project-per-Day durations are
    /// rounded to the nearest step of `roundingGridMinutes`.
    public func report(days: [Date], calendar: Calendar, roundingGridMinutes: Int, runningUntil: Date) -> [ReportDay] {
        guard let first = days.min(), let last = days.max() else { return [] }
        let entries = timeEntries(from: calendar.startOfDay(for: first), to: calendar.nextDay(after: calendar.startOfDay(for: last)))
        let targetHours = targetHours(calendar: calendar)
        let summaries = storedSummaries(days: days.map(calendar.dayNumber))
        return days.map { moment in
            let dayStart = calendar.startOfDay(for: moment)
            let dayEnd = calendar.nextDay(after: dayStart)
            let dayNumber = calendar.dayNumber(dayStart)
            let segments = entries.compactMap { entry -> ReportSegment? in
                let start = max(entry.start, dayStart)
                let end = min(entry.end ?? max(runningUntil, entry.start), dayEnd)
                guard end > start, entry.activity != nil else { return nil }
                return ReportSegment(timeEntry: entry, start: start, end: end, isRunning: entry.end == nil && end < dayEnd)
            }
            let projects = Dictionary(grouping: segments) { $0.timeEntry.activity?.project?.id }.values.map { projectSegments in
                let activities = Dictionary(grouping: projectSegments) { $0.timeEntry.activity!.id }.values
                    .map { ReportActivity(activity: $0[0].timeEntry.activity!, segments: $0.sorted { $0.start < $1.start }) }
                    .sorted(by: ReportActivity.isListed)
                let minutes = activities.reduce(0) { $0 + $1.minutes }
                let project = projectSegments[0].timeEntry.activity?.project
                let stored = summaries.first { $0.day == dayNumber && $0.projectID == project?.id }
                let summary = stored.map {
                    ProjectSummary(bullets: $0.bullets, isEdited: $0.isEdited, isPlainList: $0.isPlainList,
                                   isOutdated: $0.source != Self.summarySource(activities))
                }
                return ReportProject(project: project, activities: activities,
                                     roundedMinutes: Self.rounded(minutes, toGrid: roundingGridMinutes), summary: summary)
            }
            .sorted { Project.isListed($0.project, before: $1.project) }
            let tracked = projects.reduce(0) { $0 + $1.roundedMinutes }
            return ReportDay(day: dayStart, projects: projects.map { project in
                var project = project
                project.share = tracked > 0 ? Double(project.roundedMinutes) / Double(tracked) : 0
                return project
            }, isDayOff: targetHours.isDayOff(dayStart), targetMinutes: targetHours.minutes(on: dayStart))
        }
    }

    /// The Month view: every Day of the calendar month containing `moment`, as `report(days:…)`.
    public func report(monthOf moment: Date, calendar: Calendar, roundingGridMinutes: Int, runningUntil: Date) -> [ReportDay] {
        guard let month = calendar.dateInterval(of: .month, for: moment) else { return [] }
        let days = sequence(first: month.start) { calendar.date(byAdding: .day, value: 1, to: $0) }
            .prefix { $0 < month.end }
        return report(days: Array(days), calendar: calendar, roundingGridMinutes: roundingGridMinutes, runningUntil: runningUntil)
    }

    /// To the nearest step of the grid, halves rounded up.
    nonisolated static func rounded(_ minutes: Int, toGrid grid: Int) -> Int {
        let grid = max(grid, 1)
        return Int((Double(minutes) / Double(grid)).rounded(.toNearestOrAwayFromZero)) * grid
    }

    // MARK: Settings

    /// Whether the Report's Week and Month show Saturday and Sunday (default on).
    public var showsWeekend: Bool {
        storedSettings?.showsWeekend ?? true
    }

    public func setShowsWeekend(_ shows: Bool) throws {
        settingsForChange.showsWeekend = shows
        try save()
    }

    /// Whether the Report's Timeline shows Calendar Events (default on). Nothing else depends on it.
    public var showsCalendarEvents: Bool {
        storedSettings?.showsCalendarEvents ?? true
    }

    public func setShowsCalendarEvents(_ shows: Bool) throws {
        settingsForChange.showsCalendarEvents = shows
        try save()
    }

    /// The rounding grid for per-Project-per-Day durations, one of `roundingGrids` (default 15).
    public var roundingGridMinutes: Int {
        storedSettings?.roundingGridMinutes.flatMap { Self.roundingGrids.contains($0) ? $0 : nil } ?? 15
    }

    /// Ignores a grid that is not offered.
    public func setRoundingGridMinutes(_ minutes: Int) throws {
        guard Self.roundingGrids.contains(minutes) else { return }
        settingsForChange.roundingGridMinutes = minutes
        try save()
    }
}
