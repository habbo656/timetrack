import Foundation
import TimetrackCore

// The Report's presentation: Days, Projects, Activities, Time Entries (#21), working hours (#22) and
// Project Summaries (#25) come from TimetrackCore's Report query.

extension ReportPeriod {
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
    let entry: TimeEntryValue
    let activity: ActivityValue
    let project: ProjectValue?
    /// The Day's start.
    let day: Date
    var start: Date
    var end: Date

    var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
    /// As `ReportSegment.isRunning`: not the running Time Entry's part on an earlier Day.
    var isRunning: Bool
    /// This part selected in the calendar.
    var selection: ReportEditing.Selection { .timeEntry(entry.id, day: day) }

    /// "09:15–12:00", or "14:40–now" while running.
    var timeRange: String {
        "\(Format.time(start))–\(isRunning ? Format.now : Format.time(end))"
    }
}

/// What lies in the Timeline's second layer.
enum PlannedItem: Identifiable, Equatable, PlannedTime {
    case planned(PlannedEntryValue)
    /// Read-only.
    case event(CalendarEvent)

    var id: String {
        switch self {
        case let .planned(entry): entry.id.uuidString
        case let .event(event): "event " + event.id
        }
    }
    var title: String {
        switch self {
        case let .planned(entry): entry.description
        case let .event(event): event.title
        }
    }
    var start: Date {
        switch self {
        case let .planned(entry): entry.start
        case let .event(event): event.start
        }
    }
    var end: Date {
        switch self {
        case let .planned(entry): entry.end
        case let .event(event): event.end
        }
    }
    var selection: ReportEditing.Selection {
        switch self {
        case let .planned(entry): .planned(entry.id)
        case let .event(event): .event(event.id)
        }
    }
}

/// The part of one Planned Entry or Calendar Event on one Day.
struct PlannedSegment: Identifiable {
    var id: PlannedItem.ID { item.id }
    let item: PlannedItem
    /// `nil` also for an event.
    let project: ProjectValue?
    var start: Date
    var end: Date

    var interval: DateInterval { DateInterval(start: start, end: end) }
    var timeRange: String { "\(Format.time(start))–\(Format.time(end))" }
}

struct ActivityGroup: Identifiable {
    var id: ActivityValue.ID { activity.id }
    let activity: ActivityValue
    let segments: [EntrySegment]
    var minutes: Int { segments.reduce(0) { $0 + $1.minutes } }
}

struct ProjectGroup: Identifiable {
    /// One Project (`nil`: No Project) on one Day, by the Day's start.
    struct ID: Hashable {
        let day: Date
        let projectID: ProjectValue.ID?
    }

    let id: ID
    /// `nil` is the "No Project" group.
    let project: ProjectValue?
    let activities: [ActivityGroup]
    let summary: ProjectSummary?
    let roundedMinutes: Int
    /// The part of the Day's tracked time, 0...1 (the Month view's share bar).
    let share: Double
}

/// One Project over the whole period.
struct ProjectTotalRow: Identifiable {
    let id: ProjectValue.ID?
    /// `nil` is the "No Project" group.
    let project: ProjectValue?
    let minutes: Int
    /// The part of the period's tracked time, 0...1.
    let share: Double
}

struct DayGroup: Identifiable {
    /// By start.
    var segments: [EntrySegment] {
        projects.flatMap { $0.activities.flatMap(\.segments) }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }
    var id: Date { day }
    let day: Date
    let isDayOff: Bool
    let targetMinutes: Int
    let projects: [ProjectGroup]
    var trackedMinutes: Int { projects.reduce(0) { $0 + $1.roundedMinutes } }
}

/// What the Report shows for its period, a hidden weekend included.
struct PeriodReport {
    let days: [DayGroup]
    /// The Projects' times over all Days, longest first.
    let projectTotals: [ProjectTotalRow]
    /// By the Day's start.
    let groups: [Date: DayGroup]

    init(days: [DayGroup], projectTotals: [ProjectTotalRow]) {
        self.days = days
        self.projectTotals = projectTotals
        groups = Dictionary(uniqueKeysWithValues: days.map { ($0.day, $0) })
    }
}

@MainActor
struct ReportModel {
    let data: ProjectDirectory
    let book: ProjectBook
    /// Differs after each change to the history, working hours or Project Summaries, so that SwiftUI updates the views given this model.
    let historyRevision: Int
    /// The running Time Entry is shown with its length as of this moment (no live growth).
    let openedAt: Date
    let roundingGridMinutes: Int
    let showsCalendarEvents: Bool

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

    /// By start.
    func segments(on day: Date) -> [EntrySegment] {
        dayGroup(reportDay(for: day)).segments
    }

    /// The Day's Planned Entries and, with Show Calendar Events on, Calendar Events, by start, longer ones first.
    func plans(on day: Date) -> [PlannedSegment] {
        let start = calendar.startOfDay(for: day), end = calendar.nextDay(after: start)
        let events = showsCalendarEvents ? book.calendarEvents(from: start, to: end) : []
        let items = book.plannedEntries(from: start, to: end).map { (PlannedItem.planned($0), data.project($0.projectID)) }
            + events.map { (.event($0), nil) }
        return items.sorted { ($0.0.start, $1.0.end) < ($1.0.start, $0.0.end) }.map { item, project in
            PlannedSegment(item: item, project: project, start: max(item.start, start), end: min(item.end, end))
        }
    }

    // MARK: Grouping

    /// All these Days from one core query: calendar, side panel and totals show the same period.
    func periodReport(days: [Date]) -> PeriodReport {
        let report = book.report(days: days, calendar: calendar, roundingGridMinutes: roundingGridMinutes, runningUntil: openedAt)
        return PeriodReport(
            days: report.map(dayGroup),
            projectTotals: report.projectTotals.map {
                ProjectTotalRow(id: $0.project?.id, project: data.project($0.project?.id), minutes: $0.minutes, share: $0.share)
            })
    }

    private func dayGroup(_ report: ReportDay) -> DayGroup {
        let dayStart = report.day
        let projects = report.projects.map { group in
            let projectID = group.project?.id
            return ProjectGroup(
                id: .init(day: dayStart, projectID: projectID),
                project: data.project(projectID),
                activities: group.activities.map { ActivityGroup(activity: ActivityValue($0.activity), segments: $0.segments.compactMap(segment)) },
                summary: group.summary,
                roundedMinutes: group.roundedMinutes,
                share: group.share)
        }

        return DayGroup(day: dayStart, isDayOff: report.isDayOff, targetMinutes: report.targetMinutes, projects: projects)
    }

    // MARK: Working hours

    /// The periods of Days Off across a row of visible Days; `nil` as in `monthWeeks`.
    func daysOffBars(on days: [Date?]) -> [DaysOffBar] {
        book.daysOffBars(on: days, calendar: calendar)
    }

    /// Up to the Day of `openedAt`, whichever period is shown.
    var overtimeBalanceMinutes: Int {
        book.overtimeBalanceMinutes(calendar: calendar, roundingGridMinutes: roundingGridMinutes, asOf: openedAt)
    }

    var overtimeStart: OvertimeStart {
        book.overtimeStart(calendar: calendar)
    }

    // MARK: Export

    /// These Days as Markdown, with the running Time Entry as long as the Report shows it.
    func markdown(days: [Date], period: ReportPeriod) throws(ExportTemplateError) -> String {
        try book.markdownExport(days: days, period: period, calendar: calendar, roundingGridMinutes: roundingGridMinutes,
                                runningUntil: openedAt)
    }

    private func reportDay(for day: Date) -> ReportDay {
        book.report(days: [day], calendar: calendar, roundingGridMinutes: roundingGridMinutes, runningUntil: openedAt)[0]
    }

    /// `nil` without an Activity, which the Report leaves out already.
    private func segment(_ segment: ReportSegment) -> EntrySegment? {
        guard let activity = segment.timeEntry.activity.map({ ActivityValue($0) }), let entry = TimeEntryValue(segment.timeEntry) else { return nil }
        return EntrySegment(id: segment.id, entry: entry, activity: activity, project: data.project(activity.projectID),
                            day: calendar.startOfDay(for: segment.start), start: segment.start, end: segment.end, isRunning: segment.isRunning)
    }
}
