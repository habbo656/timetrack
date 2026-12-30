import Foundation
import TimetrackCore

// The demo data of isolated runs (docs/agents/snapshots.md), also the examples in the widget gallery. No real data here.

public struct DemoProjectSummary: Sendable {
    /// Start of the Day in local time.
    public let day: Date
    /// `nil` for the "No Project" group.
    public let projectID: ProjectValue.ID?
    public internal(set) var bullets: [String]
    public internal(set) var isEdited: Bool
    public internal(set) var isOutdated: Bool
}

/// The demo history of an isolated run, which the app tracks into its in-memory store.
public struct DemoHistory: Sendable {
    public let calendar: Calendar
    public let activities: [ActivityValue]
    public internal(set) var timeEntries: [TimeEntryValue]
    public let projectSummaries: [DemoProjectSummary]
    /// Periods of Days Off, from the first Day's start to the last Day's, by date.
    public let daysOff: [ClosedRange<Date>]
    /// Today's lie over tracked time, are ongoing in the afternoon and overlap each other.
    public let plannedEntries: [PlannedEntryValue]

    public func activity(_ id: ActivityValue.ID) -> ActivityValue? {
        activities.first { $0.id == id }
    }

    /// The history with the running Time Entry ended at `moment`, or without it if it would have no length.
    public func stoppingTracking(at moment: Date) -> DemoHistory {
        var copy = self
        guard let index = copy.timeEntries.firstIndex(where: { $0.isRunning }) else { return copy }
        if moment > copy.timeEntries[index].start {
            copy.timeEntries[index].end = moment
        } else {
            copy.timeEntries.remove(at: index)
        }
        return copy
    }
}

public enum DemoData {
    /// The demo Projects the demo history refers to. Their ids are fixed, so the app can create them in the store of an
    /// isolated run and the demo history still lines up (docs/adr/0006).
    public static let demoProjects = [
        ProjectValue(id: UUID(uuidString: "6D0C3A1E-0001-4000-8000-000000000001")!, name: "Acme", description: "Acme Portal", colorHex: "#3B82F6", isArchived: false),
        ProjectValue(id: UUID(uuidString: "6D0C3A1E-0002-4000-8000-000000000002")!, name: "Internal", description: nil, colorHex: "#10B981", isArchived: false),
        ProjectValue(id: UUID(uuidString: "6D0C3A1E-0003-4000-8000-000000000003")!, name: "Website", description: "Website Relaunch", colorHex: "#F59E0B", isArchived: false),
        ProjectValue(id: UUID(uuidString: "6D0C3A1E-0004-4000-8000-000000000004")!, name: "Legacy", description: "Legacy Migration", colorHex: "#8B5CF6", isArchived: true),
    ]

    /// Builds the history relative to `now`: the previous full Week plus the current Week up to `now`, where a Time Entry runs.
    public static func make(now: Date, calendar: Calendar = .timetrack) -> DemoHistory {
        var builder = Builder(now: now, calendar: calendar)
        return builder.build()
    }

    /// The events of the simulated Outlook calendar around `now`: a daily one on this Week's working days, two at the time of
    /// the simulated meetings (`--meeting`), one of them ongoing, and one tomorrow.
    public static func calendarEvents(now: Date, calendar: Calendar = .timetrack) -> [CalendarEvent] {
        let today = calendar.startOfDay(for: now), monday = calendar.dateInterval(of: .weekOfYear, for: now)!.start
        func event(_ title: String, _ day: Date, _ offset: Int, _ from: (Int, Int), _ to: (Int, Int), series: String? = nil) -> CalendarEvent {
            let day = calendar.date(byAdding: .day, value: offset, to: day)!
            return CalendarEvent(id: "\(title) \(offset)", title: title,
                                 start: calendar.date(bySettingHour: from.0, minute: from.1, second: 0, of: day)!,
                                 end: calendar.date(bySettingHour: to.0, minute: to.1, second: 0, of: day)!, seriesID: series)
        }
        return (0..<5).map { event("Daily", monday, $0, (9, 45), (10, 15), series: "daily") } + [
            event("Sprint review", today, 0, (14, 45), (15, 15)),
            event("Design sync", today, 0, (15, 0), (15, 30)),
            event("Quarterly planning", today, 1, (14, 0), (15, 30)),
        ]
    }
}

private struct Builder {
    let now: Date
    let calendar: Calendar

    // Projects
    var acme: ProjectValue { DemoData.demoProjects[0] }
    var internalProject: ProjectValue { DemoData.demoProjects[1] }
    var website: ProjectValue { DemoData.demoProjects[2] }
    var legacy: ProjectValue { DemoData.demoProjects[3] }

    var activities: [ActivityValue] = []
    var timeEntries: [TimeEntryValue] = []

    init(now: Date, calendar: Calendar) {
        self.now = now
        self.calendar = calendar
    }

    mutating func activity(_ description: String, _ project: ProjectValue?) -> ActivityValue.ID {
        if let existing = activities.first(where: { $0.description == description && $0.projectID == project?.id }) {
            return existing.id
        }
        let activity = ActivityValue(id: UUID(), description: description, projectID: project?.id)
        activities.append(activity)
        return activity.id
    }

    func at(_ day: Date, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }

    /// One planned Time Entry within a Day, as wall-clock times.
    struct Slot {
        let from: (hour: Int, minute: Int)
        let to: (hour: Int, minute: Int)
        let description: String
        let project: ProjectValue?

        init(_ from: (Int, Int), _ to: (Int, Int), _ description: String, _ project: ProjectValue?) {
            self.from = from
            self.to = to
            self.description = description
            self.project = project
        }
    }

    /// Daily patterns, rotated by day so the Week looks varied. The phone calls are too short for a block of
    /// their own height in the Timeline.
    func pattern(_ index: Int) -> [Slot] {
        let patterns: [[Slot]] = [
            [Slot((8, 30), (9, 15), "Sprint planning", acme),
             Slot((9, 15), (12, 0), "Code review PR 42", acme),
             Slot((13, 0), (14, 30), "Support tickets", internalProject),
             Slot((14, 30), (16, 45), "Landing page layout", website),
             Slot((16, 45), (17, 20), "Sort emails", nil)],
            [Slot((8, 0), (10, 25), "Checkout API", acme),
             Slot((10, 25), (10, 30), "Phone call", acme),
             Slot((10, 30), (11, 0), "Team standup", internalProject),
             Slot((11, 0), (12, 30), "Checkout API", acme),
             Slot((13, 15), (15, 0), "Content migration", website),
             Slot((15, 0), (16, 30), "Code review PR 42", acme)],
            [Slot((9, 0), (9, 30), "Sort emails", nil),
             Slot((9, 30), (12, 15), "Landing page layout", website),
             Slot((13, 0), (15, 20), "Checkout API", acme),
             Slot((15, 20), (15, 30), "Phone call", acme),
             Slot((15, 30), (17, 45), "Support tickets", internalProject)],
        ]
        return patterns[index % patterns.count]
    }

    mutating func build() -> DemoHistory {
        let today = calendar.startOfDay(for: now)
        let currentWeekStart = calendar.dateInterval(of: .weekOfYear, for: now)!.start
        let previousWeekStart = calendar.date(byAdding: .day, value: -7, to: currentWeekStart)!
        let dayOff = calendar.date(byAdding: .day, value: 2, to: previousWeekStart)! // previous Wednesday

        // Two weeks from the Monday after next.
        let vacation = calendar.date(byAdding: .day, value: 14, to: currentWeekStart)!
            ... calendar.date(byAdding: .day, value: 27, to: currentWeekStart)!
        // Its first Friday, overlapping the vacation.
        let holiday = calendar.date(byAdding: .day, value: 18, to: currentWeekStart)!

        // The running Time Entry started up to 40 minutes ago, never before today's midnight
        // (the only Time Entry crossing midnight is the late shift below); nothing else may overlap it.
        let runningStart = max(now.addingTimeInterval(-40 * 60), today)

        var day = previousWeekStart
        var index = 0
        while day <= today {
            defer {
                day = calendar.date(byAdding: .day, value: 1, to: day)!
                index += 1
            }
            guard !calendar.isDateInWeekend(day), day != dayOff else { continue }

            for slot in pattern(index) {
                let start = at(day, slot.from.hour, slot.from.minute)
                let end = at(day, slot.to.hour, slot.to.minute)
                guard end <= runningStart else { continue }
                timeEntries.append(TimeEntryValue(
                    id: UUID(), activityID: activity(slot.description, slot.project), start: start, end: end))
            }
        }

        // History on the archived Project: previous Monday evening.
        timeEntries.append(TimeEntryValue(
            id: UUID(), activityID: activity("Data export script", legacy),
            start: at(previousWeekStart, 18, 0), end: at(previousWeekStart, 19, 15)))

        // Late shift crossing midnight: previous Thursday 22:30 to Friday 00:45.
        let previousThursday = calendar.date(byAdding: .day, value: 3, to: previousWeekStart)!
        let previousFriday = calendar.date(byAdding: .day, value: 4, to: previousWeekStart)!
        timeEntries.append(TimeEntryValue(
            id: UUID(), activityID: activity("Production hotfix", acme),
            start: at(previousThursday, 22, 30), end: at(previousFriday, 0, 45)))

        // Running Time Entry.
        timeEntries.append(TimeEntryValue(
            id: UUID(), activityID: activity("Checkout API", acme), start: runningStart, end: nil))

        timeEntries.sort { $0.start < $1.start }

        return DemoHistory(
            calendar: calendar,
            activities: activities,
            timeEntries: timeEntries,
            projectSummaries: summaries(before: today),
            daysOff: [dayOff...dayOff, vacation, holiday...holiday],
            plannedEntries: plannedEntries(today: today)
        )
    }

    func plannedEntries(today: Date) -> [PlannedEntryValue] {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let slots = [
            (today, Slot((10, 15), (11, 15), "Architecture meeting", internalProject)),
            (today, Slot((15, 0), (16, 0), "Customer demo", website)),
            (today, Slot((16, 30), (17, 30), "Sprint planning", acme)),
            (today, Slot((17, 0), (18, 0), "Release check", internalProject)),
            (tomorrow, Slot((10, 0), (12, 0), "Checkout workshop", acme)),
            (tomorrow, Slot((11, 0), (11, 30), "Phone interview", nil)),
        ]
        return slots.map { day, slot in
            PlannedEntryValue(id: UUID(), description: slot.description, projectID: slot.project?.id,
                              start: at(day, slot.from.hour, slot.from.minute), end: at(day, slot.to.hour, slot.to.minute))
        }
    }

    /// One Project Summary per Project and Day for Days before today (today is left unsummarized).
    /// The last one is marked edited, the one before it outdated.
    func summaries(before today: Date) -> [DemoProjectSummary] {
        var groups: [Date: [ProjectValue.ID?: [String]]] = [:]
        for entry in timeEntries where !entry.isRunning {
            let day = calendar.startOfDay(for: entry.start)
            guard day < today, let activity = activities.first(where: { $0.id == entry.activityID }) else { continue }
            var descriptions = groups[day, default: [:]][activity.projectID, default: []]
            if !descriptions.contains(activity.description) { descriptions.append(activity.description) }
            groups[day, default: [:]][activity.projectID] = descriptions
        }

        var result: [DemoProjectSummary] = []
        for day in groups.keys.sorted() {
            let byProject = groups[day]!
            for projectID in byProject.keys.sorted(by: { ($0?.uuidString ?? "") < ($1?.uuidString ?? "") }) {
                result.append(DemoProjectSummary(
                    day: day, projectID: projectID,
                    bullets: byProject[projectID]!.map { "Worked on \($0.lowercased())" },
                    isEdited: false, isOutdated: false))
            }
        }
        // On the most recent summarized Days, so the default Week usually shows both markers.
        if let last = result.indices.last {
            result[last].isEdited = true
            result[last].bullets.append("Aligned next steps with the team")
        }
        if result.count > 1 { result[result.count - 2].isOutdated = true }
        return result
    }
}
