import Foundation
import Testing
import TimetrackMockData

/// The prototype's Away Time on mock data: tracking stops automatically, the user returns and resolves it.
struct AwayTimeTests {
    /// Wednesday 15:00; "Checkout API" @Acme runs since 14:20.
    static let now = MockDataTests.date(2026, 12, 16, 15, 0)
    static let awayStart = MockDataTests.date(2026, 12, 16, 14, 35)
    let data = MockData.make(now: AwayTimeTests.now)

    func activity(_ description: String) -> MockActivity {
        data.activities.first { $0.description == description }!
    }

    @Test func awayTimeEndsTheRunningTimeEntryAtItsStart() throws {
        let (away, interval) = try #require(data.simulatingAwayTime(from: Self.awayStart, returningAt: Self.now))

        #expect(away.runningTimeEntry == nil)
        #expect(away.timeEntries.last?.end == Self.awayStart)
        #expect(interval.start == Self.awayStart)
        #expect(interval.end == Self.now)
        #expect(interval.minutes == 25)
        #expect(interval.lastActivityID == activity("Checkout API").id)
    }

    @Test func noAwayTimeWhileNotTracking() {
        #expect(data.stoppingTracking(at: Self.now).simulatingAwayTime(from: Self.awayStart, returningAt: Self.now).map { $0.awayTime } == nil)
    }

    @Test func everyNonArchivedActivityCanBeChosenMostRecentFirst() {
        let choices = data.activitiesByRecentUse().map { $0.description }
        #expect(choices.count == 10) // all but "Data export script" on the archived Project
        #expect(choices.first == "Checkout API")
        #expect(choices.last == "Production hotfix")
    }

    // MARK: Resolving

    func away() throws -> (data: MockDataSet, awayTime: MockAwayTime) {
        try #require(data.simulatingAwayTime(from: Self.awayStart, returningAt: Self.now))
    }

    func runningDescription(_ data: MockDataSet) -> String? {
        data.runningTimeEntry.flatMap { data.activity($0.activityID)?.description }
    }

    @Test func assigningToTheLastActivityAndTrackingOnContinuesItsTimeEntry() throws {
        let (away, awayTime) = try away()
        let resolved = away.resolvingAwayTime(awayTime, assigningTo: .lastActivity, thenTracking: true)

        #expect(resolved.timeEntries.count == data.timeEntries.count)
        #expect(runningDescription(resolved) == "Checkout API")
        #expect(resolved.runningTimeEntry?.start == data.runningTimeEntry?.start)
    }

    @Test func assigningToTheLastActivityAndStoppingExtendsItsTimeEntryToTheReturn() throws {
        let (away, awayTime) = try away()
        let resolved = away.resolvingAwayTime(awayTime, assigningTo: .lastActivity, thenTracking: false)

        #expect(resolved.runningTimeEntry == nil)
        #expect(resolved.timeEntries.count == data.timeEntries.count)
        #expect(resolved.timeEntries.first { $0.id == data.runningTimeEntry?.id }?.end == Self.now)
    }

    @Test func assigningToAnotherActivityTracksItFromTheStartOfTheAwayTime() throws {
        let (away, awayTime) = try away()
        let meeting = away.resolvingAwayTime(awayTime, assigningTo: .activity(description: "Client call", projectID: nil), thenTracking: true)

        #expect(runningDescription(meeting) == "Client call")
        #expect(meeting.runningTimeEntry?.start == Self.awayStart)
        #expect(meeting.timeEntries.first { $0.id == data.runningTimeEntry?.id }?.end == Self.awayStart)
    }

    @Test func assigningToAChosenActivityAndStoppingRecordsTheAwayTimeOnly() throws {
        let (away, awayTime) = try away()
        let support = activity("Support tickets")
        let resolved = away.resolvingAwayTime(
            awayTime, assigningTo: .activity(description: support.description, projectID: support.projectID), thenTracking: false)

        #expect(resolved.runningTimeEntry == nil)
        #expect(resolved.activities.count == data.activities.count)
        let last = try #require(resolved.timeEntries.max { $0.start < $1.start })
        #expect(last.activityID == support.id)
        #expect(last.start == Self.awayStart)
        #expect(last.end == Self.now)
    }

    @Test func discardingAndTrackingOnRestartsTheLastActivityAtTheReturn() throws {
        let (away, awayTime) = try away()
        let resolved = away.resolvingAwayTime(awayTime, assigningTo: .discard, thenTracking: true)

        #expect(runningDescription(resolved) == "Checkout API")
        #expect(resolved.runningTimeEntry?.start == Self.now)
        #expect(!resolved.timeEntries.contains { $0.start < Self.now && ($0.end ?? Self.now) > Self.awayStart })
    }

    @Test func discardingAndStoppingLeavesTheAwayTimeUntracked() throws {
        let (away, awayTime) = try away()
        let resolved = away.resolvingAwayTime(awayTime, assigningTo: .discard, thenTracking: false)

        #expect(resolved.runningTimeEntry == nil)
        #expect(resolved.timeEntries == away.timeEntries)
    }

    @Test func choosingTheLastActivityExplicitlyActsLikeAssigningToIt() throws {
        let (away, awayTime) = try away()
        let checkout = activity("Checkout API")
        let chosen = away.resolvingAwayTime(
            awayTime, assigningTo: .activity(description: checkout.description, projectID: checkout.projectID), thenTracking: true)

        #expect(chosen.timeEntries == away.resolvingAwayTime(awayTime, assigningTo: .lastActivity, thenTracking: true).timeEntries)
    }
}
