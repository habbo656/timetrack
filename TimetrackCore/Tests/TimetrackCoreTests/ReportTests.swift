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
}
