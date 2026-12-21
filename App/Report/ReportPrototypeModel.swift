import Foundation
import TimetrackMockData

// Prototype-only presentation logic over mock data (spec #5, Phase 1).
// Phase 2 replaces this with Report queries from TimetrackCore; keep it simple, not authoritative.

/// The kind of period a Report shows.
enum ReportPeriod: String, CaseIterable, Identifiable {
    case day, week, month
    var id: Self { self }

    /// Shown in the Report's period picker.
    var title: LocalizedStringResource {
        switch self {
        case .day: LocalizedStringResource("Day", comment: "Report period")
        case .week: LocalizedStringResource("Week", comment: "Report period")
        case .month: LocalizedStringResource("Month", comment: "Report period")
        }
    }

    init?(argument: String) {
        self.init(rawValue: argument.lowercased())
    }
}

/// The visible part of one Time Entry on one Day (Time Entries crossing midnight yield two segments).
struct EntrySegment: Identifiable {
    let id: String
    let entry: MockTimeEntry
    let activity: MockActivity
    let project: MockProject?
    let start: Date
    let end: Date

    var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
    var isRunning: Bool { entry.isRunning }

    /// "09:15–12:00", or "14:40–now" while running.
    var timeRange: String {
        let end = isRunning ? String(localized: "now", comment: "End of a running Time Entry, as in 14:40–now") : Format.time(end)
        return "\(Format.time(start))–\(end)"
    }
}

struct ActivityGroup: Identifiable {
    var id: MockActivity.ID { activity.id }
    let activity: MockActivity
    let segments: [EntrySegment]
    var minutes: Int { segments.reduce(0) { $0 + $1.minutes } }
}

struct ProjectGroup: Identifiable {
    let id: String
    /// `nil` is the "No Project" group.
    let project: MockProject?
    let activities: [ActivityGroup]
    let summary: MockProjectSummary?
    let roundedMinutes: Int
}

struct DayGroup: Identifiable {
    var id: Date { day }
    let day: Date
    let isDayOff: Bool
    let targetMinutes: Int
    let projects: [ProjectGroup]
    var trackedMinutes: Int { projects.reduce(0) { $0 + $1.roundedMinutes } }
}

struct ReportPrototypeModel {
    let data: MockDataSet
    /// The running Time Entry is shown with its length as of this moment (no live growth).
    let openedAt: Date
    var roundingGridMinutes = 15

    var calendar: Calendar { data.calendar }

    // MARK: Period

    func days(period: ReportPeriod, anchor: Date, showWeekend: Bool) -> [Date] {
        let all: [Date]
        switch period {
        case .day:
            return [calendar.startOfDay(for: anchor)]
        case .week:
            let start = calendar.dateInterval(of: .weekOfYear, for: anchor)!.start
            all = (0..<7).map { calendar.date(byAdding: .day, value: $0, to: start)! }
        case .month:
            let interval = calendar.dateInterval(of: .month, for: anchor)!
            let count = calendar.range(of: .day, in: .month, for: anchor)!.count
            all = (0..<count).map { calendar.date(byAdding: .day, value: $0, to: interval.start)! }
        }
        return showWeekend ? all : all.filter { !calendar.isDateInWeekend($0) }
    }

    /// The month's Days as grid rows, Monday first; `nil` pads the Days outside the month.
    /// Without the weekend, rows have five columns.
    func monthWeeks(anchor: Date, showWeekend: Bool) -> [[Date?]] {
        let days = days(period: .month, anchor: anchor, showWeekend: showWeekend)
        let columns = showWeekend ? 7 : 5
        guard let first = days.first else { return [] }
        let leading = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: leading) + days
        while cells.count % columns != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: columns).map { Array(cells[$0..<$0 + columns]) }
    }

    func shifted(_ anchor: Date, period: ReportPeriod, by step: Int) -> Date {
        let component: Calendar.Component = switch period {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        }
        return calendar.date(byAdding: component, value: step, to: anchor)!
    }

    // MARK: Time Entries

    func segments(on day: Date) -> [EntrySegment] {
        let dayStart = calendar.startOfDay(for: day)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)!
        return data.timeEntries.compactMap { entry in
            let end = entry.end ?? openedAt
            let start = max(entry.start, dayStart), clippedEnd = min(end, dayEnd)
            guard start < clippedEnd, let activity = data.activity(entry.activityID) else { return nil }
            return EntrySegment(
                id: "\(entry.id)-\(dayStart.timeIntervalSince1970)",
                entry: entry, activity: activity, project: data.project(activity.projectID),
                start: start, end: clippedEnd)
        }
    }

    // MARK: Grouping

    func dayGroup(for day: Date) -> DayGroup {
        let dayStart = calendar.startOfDay(for: day)
        let segments = segments(on: dayStart)

        let byProject = Dictionary(grouping: segments) { $0.project?.id }
        let projects = byProject.map { projectID, projectSegments in
            let byActivity = Dictionary(grouping: projectSegments) { $0.activity.id }
            let activities = byActivity.values
                .map { ActivityGroup(activity: $0[0].activity, segments: $0.sorted { $0.start < $1.start }) }
                .sorted { $0.minutes > $1.minutes }
            let total = activities.reduce(0) { $0 + $1.minutes }
            return ProjectGroup(
                id: "\(dayStart.timeIntervalSince1970)-\(projectID?.uuidString ?? "none")",
                project: data.project(projectID),
                activities: activities,
                summary: data.projectSummaries.first { $0.day == dayStart && $0.projectID == projectID },
                roundedMinutes: rounded(total))
        }
        .sorted { lhs, rhs in
            // Projects by name, "No Project" last.
            switch (lhs.project, rhs.project) {
            case let (l?, r?): l.name < r.name
            case (nil, _): false
            case (_, nil): true
            }
        }

        let isDayOff = data.daysOff.contains(dayStart)
        return DayGroup(day: dayStart, isDayOff: isDayOff, targetMinutes: isDayOff ? 0 : target(for: dayStart), projects: projects)
    }

    func target(for day: Date) -> Int {
        // Calendar weekday: 1 = Sunday … 7 = Saturday.
        let weekday: Weekday = switch calendar.component(.weekday, from: day) {
        case 1: .sunday
        case 2: .monday
        case 3: .tuesday
        case 4: .wednesday
        case 5: .thursday
        case 6: .friday
        default: .saturday
        }
        return data.targetMinutes[weekday] ?? 0
    }

    /// To the nearest step of the rounding grid.
    func rounded(_ minutes: Int) -> Int {
        Int((Double(minutes) / Double(roundingGridMinutes)).rounded()) * roundingGridMinutes
    }
}
