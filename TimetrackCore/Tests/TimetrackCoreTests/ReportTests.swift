import Foundation
import Testing
import TimetrackCore

/// The Report's Days (spec #5, stories on the Report; ticket #21): Time Entries grouped by Day, then Project
/// (incl. No Project), split at midnight, per-Project-per-Day durations rounded to the grid.
@MainActor
struct ReportTests {
    static let monday = TrackingTests.monday // 2026-12-14 00:00 UTC
    let calendar = TrackingTests.utc
    let clock = TestClock(now: monday.addingTimeInterval(9 * 3600))
    let book: ProjectBook
    let acme: Project
    let beta: Project

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        beta = try book.createProject(name: "Beta", description: nil, colorHex: "#10B981")
    }

    func at(day: Int = 0, _ hour: Int, _ minute: Int = 0) -> Date {
        Self.monday.addingTimeInterval(Double(day * 86_400 + hour * 3600 + minute * 60))
    }

    /// Tracks `text` from `start` to `end` (`nil`: keeps running).
    func track(_ text: String, from start: Date, to end: Date?) throws {
        clock.now = start
        try book.submitInputLine(text)
        guard let end else { return }
        clock.now = end
        try book.stopTracking()
    }

    func report(_ days: [Date], grid: Int = 15, asOf: Date? = nil) -> [ReportDay] {
        book.report(days: days, calendar: calendar, roundingGridMinutes: grid, runningUntil: asOf ?? clock.now)
    }

    @Test func groupsByDayThenProjectWithNoProjectLast() throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try track("Read mail", from: at(10), to: at(10, 30))
        try track("Plan @Beta", from: at(10, 30), to: at(11))
        try track("Fix login @Acme", from: at(11), to: at(12))
        try track("Review @Beta", from: at(day: 1, 9), to: at(day: 1, 9, 45))

        let days = report([at(0), at(day: 1, 0), at(day: 2, 0)])

        #expect(days.map(\.day) == [at(0), at(day: 1, 0), at(day: 2, 0)])
        #expect(days[0].projects.map { $0.project?.name } == ["Acme", "Beta", nil])
        #expect(days[0].projects.map(\.minutes) == [120, 30, 30])
        #expect(days[0].projects[0].activities.map { $0.activity.descriptionText } == ["Fix login"])
        #expect(days[0].projects[0].activities[0].segments.map(\.start) == [at(9), at(11)])
        #expect(days[1].projects.map { $0.project?.name } == ["Beta"])
        #expect(days[2].projects.isEmpty)
        #expect(days[2].trackedMinutes == 0)
    }

    @Test func activitiesAreOrderedByDurationLongestFirst() throws {
        try track("Short @Acme", from: at(9), to: at(9, 10))
        try track("Long @Acme", from: at(9, 10), to: at(10))
        #expect(report([at(0)])[0].projects[0].activities.map { $0.activity.descriptionText } == ["Long", "Short"])
    }

    @Test func equallyLongActivitiesAreOrderedByDescription() throws {
        for (index, name) in ["Review", "Email", "Plan"].enumerated() {
            try track("\(name) @Acme", from: at(9 + index), to: at(10 + index))
        }
        #expect(report([at(0)])[0].projects[0].activities.map { $0.activity.descriptionText } == ["Email", "Plan", "Review"])
    }

    @Test func timeEntryCrossingMidnightCountsTowardsBothDays() throws {
        try track("Deploy @Acme", from: at(23, 20), to: at(day: 1, 0, 50))

        let days = report([at(0), at(day: 1, 0)], grid: 1)

        #expect(days[0].projects[0].minutes == 40)
        #expect(days[0].projects[0].activities[0].segments[0].end == at(day: 1, 0))
        #expect(days[1].projects[0].minutes == 50)
        #expect(days[1].projects[0].activities[0].segments[0].start == at(day: 1, 0))
        #expect(days[0].projects[0].activities[0].segments[0].timeEntry === days[1].projects[0].activities[0].segments[0].timeEntry)
    }

    @Test func runningTimeEntryCountsUpToTheGivenMoment() throws {
        try track("Fix login @Acme", from: at(9), to: nil)
        clock.now = at(11)

        let segment = report([at(0)], grid: 1, asOf: at(9, 40))[0].projects[0].activities[0].segments[0]

        #expect(segment.isRunning)
        #expect(segment.end == at(9, 40))
        #expect(segment.minutes == 40)
    }

    @Test func runningTimeEntrySinceYesterdayRunsOnlyToday() throws {
        try track("Deploy @Acme", from: at(22, 30), to: nil)
        clock.now = at(day: 1, 0, 50)

        let segments = report([at(0), at(day: 1, 0)], grid: 1, asOf: clock.now).map { $0.projects[0].activities[0].segments[0] }

        #expect(segments.map(\.isRunning) == [false, true])
        #expect(segments.map(\.end) == [at(day: 1, 0), at(day: 1, 0, 50)])
    }

    @Test(arguments: [
        (1, 37, 37), (5, 37, 35), (6, 37, 36), (10, 37, 40), (15, 37, 30), (30, 37, 30), (60, 37, 60),
        (15, 7, 0), (15, 8, 15), (5, 2, 0), (60, 29, 0), (60, 30, 60), (6, 3, 6),
    ])
    func perProjectDurationRoundsToTheNearestGridStep(grid: Int, tracked: Int, rounded: Int) throws {
        try track("Fix login @Acme", from: at(9), to: at(9, tracked))
        let project = report([at(0)], grid: grid)[0].projects[0]
        #expect(project.roundedMinutes == rounded)
        #expect(project.minutes == tracked)
    }

    @Test func dayTotalSumsTheRoundedProjectDurationsWhileActivitiesStayUnrounded() throws {
        try track("Fix login @Acme", from: at(9), to: at(9, 8)) // 8 → 15
        try track("Docs @Acme", from: at(9, 8), to: at(9, 16)) // Acme 16 → 15
        try track("Plan @Beta", from: at(10), to: at(10, 8)) // 8 → 15
        try track("Read mail", from: at(11), to: at(11, 8)) // 8 → 15

        let day = report([at(0)])[0]

        #expect(day.projects.map(\.roundedMinutes) == [15, 15, 15])
        #expect(day.trackedMinutes == 45)
        #expect(day.projects[0].activities.map(\.minutes) == [8, 8])
        #expect(day.projects[0].activities[0].segments[0].minutes == 8)
    }

    // MARK: Month (ticket #23)

    @Test func projectSharesSplitTheDayByRoundedDuration() throws {
        try track("Fix login @Acme", from: at(9), to: at(9, 50)) // 50 → 45
        try track("Plan @Beta", from: at(10), to: at(10, 10)) // 10 → 15
        try track("Read mail", from: at(11), to: at(11, 3)) // 3 → 0

        let day = report([at(0)])[0]

        #expect(day.projects.map(\.share) == [0.75, 0.25, 0])
    }

    @Test func dayWithoutRoundedTimeHasNoShares() throws {
        try track("Read mail", from: at(11), to: at(11, 3)) // 3 → 0
        #expect(report([at(0)])[0].projects.map(\.share) == [0])
    }

    @Test func monthHoldsEveryDayOfTheCalendarMonth() throws {
        try track("Deploy @Acme", from: at(day: -14, 0, 30), to: at(day: -14, 1)) // 2026-11-30, the day before
        try track("Fix login @Acme", from: at(day: 3, 9), to: at(day: 3, 10)) // Thursday 2026-12-17
        try track("Close year @Beta", from: at(day: 17, 23), to: at(day: 18, 1)) // 2026-12-31 into 2027-01-01

        let days = book.report(monthOf: at(day: 3, 12), calendar: calendar, roundingGridMinutes: 15, runningUntil: clock.now)

        #expect(days.count == 31)
        #expect(days.first?.day == at(day: -13, 0))
        #expect(days.last?.day == at(day: 17, 0))
        #expect(days.map(\.trackedMinutes).reduce(0, +) == 120)
        #expect(days[16].projects.map { $0.project?.name } == ["Acme"])
        #expect(days[30].projects.map(\.minutes) == [60])
    }

    // MARK: Project totals (ticket #80)

    @Test func projectTotalsSumTheTimesRoundedPerDay() throws {
        try track("Fix login @Acme", from: at(9), to: at(9, 8)) // 8 → 15
        try track("Fix login @Acme", from: at(day: 1, 9), to: at(day: 1, 9, 8)) // 8 → 15; 16 together would give 15

        let totals = report([at(0), at(day: 1, 0), at(day: 2, 0)]).projectTotals

        #expect(totals.map { $0.project?.name } == ["Acme"])
        #expect(totals.map(\.minutes) == [30])
    }

    @Test func projectTotalsComeLongestFirstWithNoProjectLikeAProject() throws {
        try track("Plan @Beta", from: at(9), to: at(10))
        try track("Read mail", from: at(10), to: at(12))
        try track("Fix login @Acme", from: at(day: 1, 9), to: at(day: 1, 10))
        try track("Deploy @Acme", from: at(day: 2, 9), to: at(day: 2, 12))

        let totals = report([at(0), at(day: 1, 0), at(day: 2, 0)]).projectTotals

        #expect(totals.map { $0.project?.name } == ["Acme", nil, "Beta"])
        #expect(totals.map(\.minutes) == [240, 120, 60])
    }

    @Test func equalProjectTotalsAreOrderedByNameNoProjectLast() throws {
        try track("Read mail", from: at(9), to: at(10))
        try track("Plan @Beta", from: at(10), to: at(11))
        try track("Fix login @Acme", from: at(11), to: at(12))
        #expect(report([at(0)]).projectTotals.map { $0.project?.name } == ["Acme", "Beta", nil])
    }

    @Test func projectTotalsCountAHiddenWeekendAndAddUpToTracked() throws {
        try book.setShowsWeekend(false)
        try track("Fix login @Acme", from: at(9), to: at(10, 5)) // 65 → 60
        try track("Read mail", from: at(11), to: at(11, 20)) // 20 → 15
        try track("Deploy @Acme", from: at(day: 5, 9), to: at(day: 5, 9, 40)) // Saturday, 40 → 45
        try track("Plan @Beta", from: at(day: 6, 9), to: at(day: 6, 9, 5)) // Sunday, 5 → 0

        let week = report((0..<7).map { at(day: $0, 0) })

        #expect(week.projectTotals.map { $0.project?.name } == ["Acme", nil, "Beta"])
        #expect(week.projectTotals.map(\.minutes) == [105, 15, 0])
        #expect(week.projectTotals.map(\.share) == [0.875, 0.125, 0])
        #expect(week.reduce(0) { $0 + $1.trackedMinutes } == 120)
    }

    @Test func daysWithoutTrackedTimeHaveNoProjectTotals() {
        #expect(report([at(0), at(day: 1, 0)]).projectTotals.isEmpty)
    }
}
