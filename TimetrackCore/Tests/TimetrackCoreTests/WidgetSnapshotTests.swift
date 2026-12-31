import Foundation
import Testing
import TimetrackCore

/// What the app writes for the widgets, and what they make of it as time passes (#82).
@MainActor
struct WidgetSnapshotTests {
    static let monday = TrackingTests.monday // 2026-12-14 00:00 UTC
    let calendar = TrackingTests.utc
    let clock = TestClock(now: monday.addingTimeInterval(9 * 3600))
    let book: ProjectBook

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        _ = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        _ = try book.createProject(name: "Beta", description: nil, colorHex: "#10B981")
    }

    func at(day: Int = 0, _ hour: Int, _ minute: Int = 0) -> Date {
        Self.monday.addingTimeInterval(Double(day * 86_400 + hour * 3600 + minute * 60))
    }

    func track(_ text: String, from start: Date, to end: Date?) throws {
        clock.now = start
        try book.submitInputLine(text)
        guard let end else { return }
        clock.now = end
        try book.stopTracking()
    }

    /// Written at `moment` and read back from its file format.
    func snapshot(at moment: Date, grid: Int = 15) throws -> WidgetSnapshot {
        clock.now = moment
        let snapshot = book.widgetSnapshot(calendar: calendar, roundingGridMinutes: grid)
        return try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(snapshot))
    }

    @Test func showsTodaysProjectsLongestFirstAgainstTheTarget() throws {
        try track("Mail", from: at(8), to: at(8, 30))
        try track("Plan @Beta", from: at(8, 30), to: at(9))
        try track("Login @Acme", from: at(9), to: at(11))
        try track("Blink @Beta", from: at(day: -1, 9), to: at(day: -1, 10))

        let state = try snapshot(at: at(12)).state(at: at(12), calendar: calendar)

        #expect(state.running == nil)
        #expect(state.projects.map { $0.project?.name } == ["Acme", "Beta", nil])
        #expect(state.projects.map(\.minutes) == [120, 30, 30])
        #expect(state.trackedMinutes == 180)
        #expect(state.targetMinutes == 480)
        #expect(state.differenceMinutes == -300)
    }

    /// The widget counts on from an old snapshot exactly as the Report would at that moment.
    @Test(arguments: [0, 1, 7, 8, 23, 59, 180], [0.0, 29, 30, 59.9])
    func countsTheRunningTimeEntryOnLikeTheReport(minutes: Int, seconds: Double) throws {
        try track("Login @Acme", from: at(9), to: at(9, 20))
        try track("Plan @Beta", from: at(9, 20), to: at(9, 50))
        try track("Fix @Acme", from: at(10), to: nil)
        let snapshot = try snapshot(at: at(10))

        let later = at(10, minutes).addingTimeInterval(seconds)
        clock.now = later
        let state = snapshot.state(at: later, calendar: calendar)

        #expect(state.running?.activity == "Fix")
        #expect(state.running?.project?.name == "Acme")
        #expect(state.running?.start == at(10))
        #expect(state.trackedMinutes == book.trackedMinutes(onDayOf: later, calendar: calendar, roundingGridMinutes: 15))
        // Every single minute.
        let exact = try self.snapshot(at: at(10), grid: 1)
        clock.now = later
        #expect(exact.state(at: later, calendar: calendar).trackedMinutes
            == book.trackedMinutes(onDayOf: later, calendar: calendar, roundingGridMinutes: 1))
    }

    @Test func aTimeEntryRunningSinceYesterdayCountsOnceFromMidnight() throws {
        try track("Deploy @Beta", from: at(23), to: nil)

        let state = try snapshot(at: at(day: 1, 0, 30)).state(at: at(day: 1, 0, 45), calendar: calendar)

        #expect(state.projects.map(\.minutes) == [45])
    }

    @Test func aNewDayStartsWithTheRunningTimeEntrysPartOnly() throws {
        try track("Login @Acme", from: at(9), to: at(11))
        try track("Deploy @Beta", from: at(23), to: nil)
        let snapshot = try snapshot(at: at(23, 30))

        let state = snapshot.state(at: at(day: 1, 0, 45), calendar: calendar)

        #expect(state.projects.map { $0.project?.name } == ["Beta"])
        #expect(state.projects.map(\.minutes) == [45])
    }

    @Test func laterDaysHaveTheirOwnTargetHours() throws {
        try track("Login @Acme", from: at(9), to: at(11))
        try book.addDaysOff(from: at(day: 1, 0), to: at(day: 1, 0), calendar: calendar)
        let snapshot = try snapshot(at: at(12))

        let dayOff = snapshot.state(at: at(day: 1, 8), calendar: calendar)
        #expect(dayOff.isDayOff)
        #expect(dayOff.targetMinutes == 0)
        #expect(dayOff.trackedMinutes == 0)
        #expect(snapshot.state(at: at(day: 2, 8), calendar: calendar).targetMinutes == 480)
        let saturday = snapshot.state(at: at(day: 5, 8), calendar: calendar)
        #expect(saturday.targetMinutes == 0)
        #expect(!saturday.isDayOff)
    }

    @Test func projectsRoundedToNothingAreLeftOut() throws {
        try track("Login @Acme", from: at(9), to: at(9, 5))
        #expect(try snapshot(at: at(10)).state(at: at(10), calendar: calendar).projects.isEmpty)
    }

    /// Otherwise the app would reload the widgets every minute.
    @Test func passingTimeDoesNotChangeTheContentButAnEditAndANewDayDo() throws {
        try track("Login @Acme", from: at(9), to: nil)
        let first = try snapshot(at: at(9, 10))
        #expect(try snapshot(at: at(9, 40)).hasSameContent(as: first))
        #expect(try !snapshot(at: at(day: 1, 0, 1)).hasSameContent(as: first))
        clock.now = at(9, 50)
        try book.stopTracking()
        #expect(try !snapshot(at: at(9, 50)).hasSameContent(as: first))
    }

    @Test func trackingCountsAsStoppedWhenTheAppIsGone() throws {
        try track("Login @Acme", from: at(9), to: nil)
        let snapshot = try snapshot(at: at(10))

        #expect(snapshot.current(at: at(10, 4), calendar: calendar).state(at: at(10, 4), calendar: calendar).running != nil)
        let gone = snapshot.current(at: at(12), calendar: calendar).state(at: at(12), calendar: calendar)
        #expect(gone.running == nil)
        #expect(gone.trackedMinutes == 60)
        #expect(snapshot.current(at: at(day: 1, 8), calendar: calendar).state(at: at(day: 1, 8), calendar: calendar).trackedMinutes == 0)
    }

    @Test func quittingEndsTheRunningTimeEntry() throws {
        try track("Login @Acme", from: at(9), to: nil)
        let state = try snapshot(at: at(10)).stopped(at: at(10), calendar: calendar).state(at: at(10), calendar: calendar)
        #expect(state.running == nil)
        #expect(state.trackedMinutes == 60)
    }

    @Test func changesEveryFullMinuteWhileTrackingAndOtherwiseWithTheDay() throws {
        let now = at(10).addingTimeInterval(20)
        #expect(try snapshot(at: now).changes(from: now, calendar: calendar).prefix(3) == [now, at(day: 1, 0), at(day: 2, 0)])
        try track("Login @Acme", from: at(9), to: nil)
        #expect(try snapshot(at: now).changes(from: now, calendar: calendar).prefix(3) == [now, at(10, 1), at(10, 2)])
    }
}
