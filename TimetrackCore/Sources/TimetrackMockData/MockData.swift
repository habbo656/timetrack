import Foundation

// Mock data for the Phase 1 UI prototype (spec #5, "Delivery order: UI first").
// Plain value types named after GLOSSARY.md; replaced by TimetrackCore in Phase 2.

public struct MockProject: Identifiable, Hashable, Sendable {
    public let id: UUID
    /// A single word, written as `@Name` in the input line.
    public var name: String
    /// Optional longer designation, shown next to the name; never used for `@Name`.
    public var description: String?
    /// sRGB hex, e.g. "#3B82F6".
    public var colorHex: String
    public var isArchived: Bool

    public init(id: UUID, name: String, description: String?, colorHex: String, isArchived: Bool) {
        self.id = id
        self.name = name
        self.description = description
        self.colorHex = colorHex
        self.isArchived = isArchived
    }
}

public struct MockActivity: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var description: String
    public var projectID: MockProject.ID?

    public init(id: UUID, description: String, projectID: MockProject.ID?) {
        self.id = id
        self.description = description
        self.projectID = projectID
    }
}

public struct MockTimeEntry: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var activityID: MockActivity.ID
    public var start: Date
    /// `nil` while the Time Entry is running.
    public var end: Date?

    public var isRunning: Bool { end == nil }

    public init(id: UUID, activityID: MockActivity.ID, start: Date, end: Date?) {
        self.id = id
        self.activityID = activityID
        self.start = start
        self.end = end
    }
}

public struct MockProjectSummary: Identifiable, Hashable, Sendable {
    public let id: UUID
    /// Start of the Day in local time.
    public var day: Date
    /// `nil` for the "No Project" group.
    public var projectID: MockProject.ID?
    public var bullets: [String]
    public var isEdited: Bool
    public var isOutdated: Bool
}

public struct MockDataSet: Sendable {
    /// The moment the data set was generated for; the running Time Entry runs up to it.
    public var now: Date
    public var calendar: Calendar
    public var projects: [MockProject]
    public var activities: [MockActivity]
    public var timeEntries: [MockTimeEntry]
    public var projectSummaries: [MockProjectSummary]
    /// Periods of Days Off, from the first Day's start to the last Day's, by date.
    public var daysOff: [ClosedRange<Date>]

    public func project(_ id: MockProject.ID?) -> MockProject? {
        guard let id else { return nil }
        return projects.first { $0.id == id }
    }

    public func activity(_ id: MockActivity.ID) -> MockActivity? {
        activities.first { $0.id == id }
    }

    public var runningTimeEntry: MockTimeEntry? {
        timeEntries.first(where: \.isRunning)
    }

    /// The data set with the running Time Entry ended at `moment`; unchanged when nothing runs.
    /// A Time Entry that would end at or before its start is discarded, and its Activity with it
    /// once it has no Time Entries left. Backs "Stop Tracking" and starting from the input line.
    public func stoppingTracking(at moment: Date) -> MockDataSet {
        var copy = self
        guard let index = copy.timeEntries.firstIndex(where: \.isRunning) else { return copy }
        let entry = copy.timeEntries[index]
        if moment > entry.start {
            copy.timeEntries[index].end = moment
        } else {
            copy.timeEntries.remove(at: index)
            copy.removeActivityIfUnused(entry.activityID)
        }
        return copy
    }
}

public enum MockData {
    /// The demo Projects the mock history refers to. Their ids are fixed, so the app can seed them
    /// into its Project store on first launch and the mock history still lines up (#15).
    public static let demoProjects = [
        MockProject(id: UUID(uuidString: "6D0C3A1E-0001-4000-8000-000000000001")!, name: "Acme", description: "Acme Portal", colorHex: "#3B82F6", isArchived: false),
        MockProject(id: UUID(uuidString: "6D0C3A1E-0002-4000-8000-000000000002")!, name: "Internal", description: nil, colorHex: "#10B981", isArchived: false),
        MockProject(id: UUID(uuidString: "6D0C3A1E-0003-4000-8000-000000000003")!, name: "Website", description: "Website Relaunch", colorHex: "#F59E0B", isArchived: false),
        MockProject(id: UUID(uuidString: "6D0C3A1E-0004-4000-8000-000000000004")!, name: "Legacy", description: "Legacy Migration", colorHex: "#8B5CF6", isArchived: true),
    ]

    /// Calendar with Monday as first weekday, matching the Report's Week. It follows the Mac's time zone, as the date
    /// formats and pickers do; otherwise Days would shift against them when the zone changes while the app runs.
    public static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    /// Builds the data set relative to `now`: the previous full Week plus the current Week up to `now`,
    /// so the prototype always shows recent data.
    public static func make(now: Date = .now, calendar: Calendar = MockData.calendar) -> MockDataSet {
        var builder = Builder(now: now, calendar: calendar)
        return builder.build()
    }
}

private struct Builder {
    let now: Date
    let calendar: Calendar

    // Projects
    var acme: MockProject { MockData.demoProjects[0] }
    var internalProject: MockProject { MockData.demoProjects[1] }
    var website: MockProject { MockData.demoProjects[2] }
    var legacy: MockProject { MockData.demoProjects[3] }

    var activities: [MockActivity] = []
    var timeEntries: [MockTimeEntry] = []

    init(now: Date, calendar: Calendar) {
        self.now = now
        self.calendar = calendar
    }

    mutating func activity(_ description: String, _ project: MockProject?) -> MockActivity.ID {
        if let existing = activities.first(where: { $0.description == description && $0.projectID == project?.id }) {
            return existing.id
        }
        let activity = MockActivity(id: UUID(), description: description, projectID: project?.id)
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
        let project: MockProject?

        init(_ from: (Int, Int), _ to: (Int, Int), _ description: String, _ project: MockProject?) {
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

    mutating func build() -> MockDataSet {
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
                timeEntries.append(MockTimeEntry(
                    id: UUID(), activityID: activity(slot.description, slot.project), start: start, end: end))
            }
        }

        // History on the archived Project: previous Monday evening.
        timeEntries.append(MockTimeEntry(
            id: UUID(), activityID: activity("Data export script", legacy),
            start: at(previousWeekStart, 18, 0), end: at(previousWeekStart, 19, 15)))

        // Late shift crossing midnight: previous Thursday 22:30 to Friday 00:45.
        let previousThursday = calendar.date(byAdding: .day, value: 3, to: previousWeekStart)!
        let previousFriday = calendar.date(byAdding: .day, value: 4, to: previousWeekStart)!
        timeEntries.append(MockTimeEntry(
            id: UUID(), activityID: activity("Production hotfix", acme),
            start: at(previousThursday, 22, 30), end: at(previousFriday, 0, 45)))

        // Running Time Entry.
        timeEntries.append(MockTimeEntry(
            id: UUID(), activityID: activity("Checkout API", acme), start: runningStart, end: nil))

        timeEntries.sort { $0.start < $1.start }

        return MockDataSet(
            now: now,
            calendar: calendar,
            projects: [acme, internalProject, website, legacy],
            activities: activities,
            timeEntries: timeEntries,
            projectSummaries: summaries(before: today),
            daysOff: [dayOff...dayOff, vacation, holiday...holiday]
        )
    }

    /// One Project Summary per Project and Day for Days before today (today is left unsummarized).
    /// The last one is marked edited, the one before it outdated.
    func summaries(before today: Date) -> [MockProjectSummary] {
        var groups: [Date: [MockProject.ID?: [String]]] = [:]
        for entry in timeEntries where !entry.isRunning {
            let day = calendar.startOfDay(for: entry.start)
            guard day < today, let activity = activities.first(where: { $0.id == entry.activityID }) else { continue }
            var descriptions = groups[day, default: [:]][activity.projectID, default: []]
            if !descriptions.contains(activity.description) { descriptions.append(activity.description) }
            groups[day, default: [:]][activity.projectID] = descriptions
        }

        var result: [MockProjectSummary] = []
        for day in groups.keys.sorted() {
            let byProject = groups[day]!
            for projectID in byProject.keys.sorted(by: { ($0?.uuidString ?? "") < ($1?.uuidString ?? "") }) {
                result.append(MockProjectSummary(
                    id: UUID(), day: day, projectID: projectID,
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
