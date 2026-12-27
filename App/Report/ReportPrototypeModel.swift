import Foundation
import TimetrackCore
import TimetrackMockData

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
    let entry: MockTimeEntry
    let activity: MockActivity
    let project: MockProject?
    /// The Day's start.
    let day: Date
    var start: Date
    var end: Date

    var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
    var isRunning: Bool { entry.isRunning }
    /// This part selected in the calendar.
    var selection: ReportEditing.Selection { .timeEntry(entry.id, day: day) }

    /// "09:15–12:00", or "14:40–now" while running.
    var timeRange: String {
        "\(Format.time(start))–\(isRunning ? Format.now : Format.time(end))"
    }
}

struct ActivityGroup: Identifiable {
    var id: MockActivity.ID { activity.id }
    let activity: MockActivity
    let segments: [EntrySegment]
    var minutes: Int { segments.reduce(0) { $0 + $1.minutes } }
}

struct ProjectGroup: Identifiable {
    /// One Project (`nil`: No Project) on one Day, by the Day's start.
    struct ID: Hashable {
        let day: Date
        let projectID: MockProject.ID?
    }

    let id: ID
    /// `nil` is the "No Project" group.
    let project: MockProject?
    let activities: [ActivityGroup]
    let summary: ProjectSummary?
    let roundedMinutes: Int
    /// The part of the Day's tracked time, 0...1 (the Month view's share bar).
    let share: Double
}

/// One Project over the whole period.
struct ProjectTotalRow: Identifiable {
    let id: MockProject.ID?
    /// `nil` is the "No Project" group.
    let project: MockProject?
    let minutes: Int
    /// The part of the period's tracked time, 0...1.
    let share: Double
}

struct DayGroup: Identifiable {
    var id: Date { day }
    let day: Date
    let isDayOff: Bool
    let targetMinutes: Int
    let projects: [ProjectGroup]
    var trackedMinutes: Int { projects.reduce(0) { $0 + $1.roundedMinutes } }
}

@MainActor
struct ReportPrototypeModel {
    let data: MockDataSet
    let book: ProjectBook
    /// Differs after each change to the history, working hours or Project Summaries, so that SwiftUI updates the views given this model.
    let historyRevision: Int
    /// The running Time Entry is shown with its length as of this moment (no live growth).
    let openedAt: Date
    let roundingGridMinutes: Int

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
        reportDay(for: day).projects.flatMap { $0.activities.flatMap(\.segments) }.map(segment)
    }

    // MARK: Grouping

    func dayGroup(for day: Date) -> DayGroup {
        dayGroup(reportDay(for: day))
    }

    /// The Month view's Days from one core query, by the Day's start.
    func monthGroups(anchor: Date) -> [Date: DayGroup] {
        let days = book.report(monthOf: anchor, calendar: calendar, roundingGridMinutes: roundingGridMinutes, runningUntil: openedAt)
        return Dictionary(uniqueKeysWithValues: days.map { ($0.day, dayGroup($0)) })
    }

    /// The Projects' times over all these Days, longest first.
    func projectTotals(days: [Date]) -> [ProjectTotalRow] {
        book.report(days: days, calendar: calendar, roundingGridMinutes: roundingGridMinutes, runningUntil: openedAt)
            .projectTotals.map {
                ProjectTotalRow(id: $0.project?.id, project: data.project($0.project?.id), minutes: $0.minutes, share: $0.share)
            }
    }

    private func dayGroup(_ report: ReportDay) -> DayGroup {
        let dayStart = report.day
        let projects = report.projects.map { group in
            let projectID = group.project?.id
            return ProjectGroup(
                id: .init(day: dayStart, projectID: projectID),
                project: data.project(projectID),
                activities: group.activities.map { ActivityGroup(activity: MockActivity($0.activity), segments: $0.segments.map(segment)) },
                summary: group.summary,
                roundedMinutes: group.roundedMinutes,
                share: group.share)
        }

        return DayGroup(day: dayStart, isDayOff: report.isDayOff, targetMinutes: report.targetMinutes, projects: projects)
    }

    // MARK: Working hours

    func isDayOff(_ day: Date) -> Bool {
        book.isDayOff(day, calendar: calendar)
    }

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

    private func segment(_ segment: ReportSegment) -> EntrySegment {
        // The Report holds only Time Entries with an Activity.
        let activity = MockActivity(segment.timeEntry.activity!)
        let entry = MockTimeEntry(segment.timeEntry)!
        return EntrySegment(id: segment.id, entry: entry, activity: activity, project: data.project(activity.projectID),
                            day: calendar.startOfDay(for: segment.start), start: segment.start, end: segment.end)
    }
}
