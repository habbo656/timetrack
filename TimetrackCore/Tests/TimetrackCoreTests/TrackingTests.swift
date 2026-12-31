import Foundation
import Testing
import TimetrackCore

/// Starting and stopping tracking (spec #5, stories 3–7, 12–16; ticket #16) through the public API,
/// on an in-memory store with an injected clock.
@MainActor
struct TrackingTests {
    static let monday = Date(timeIntervalSinceReferenceDate: 818_899_200) // 2026-12-14 00:00 UTC
    let clock = TestClock(now: monday.addingTimeInterval(9 * 3600))
    let book: ProjectBook
    let acme: Project

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
    }

    func advance(minutes: Double) { clock.now.addTimeInterval(minutes * 60) }

    // MARK: Parsing

    @Test func freeTextStartsAnActivityWithoutProject() {
        #expect(book.parseInputLine("  Write   release notes ") == .success(.start(description: "Write release notes", project: nil)))
    }

    @Test func atNameAnywhereSelectsTheProjectIgnoringCase() {
        #expect(book.parseInputLine("@acme Fix login") == .success(.start(description: "Fix login", project: acme)))
        #expect(book.parseInputLine("Fix @ACME login") == .success(.start(description: "Fix login", project: acme)))
        #expect(book.parseInputLine("@Acme Fix @acme") == .success(.start(description: "Fix", project: acme)))
    }

    @Test func unknownOrArchivedProjectIsRejected() throws {
        let legacy = try book.createProject(name: "Legacy", description: nil, colorHex: "#8B5CF6")
        try book.archive(legacy)
        #expect(book.parseInputLine("Fix login @Acmee") == .failure(.unknownProject("Acmee")))
        #expect(book.parseInputLine("Export @legacy") == .failure(.unknownProject("legacy")))
    }

    @Test func severalProjectsOrNoDescriptionAreRejected() throws {
        try book.createProject(name: "Internal", description: nil, colorHex: "#10B981")
        #expect(book.parseInputLine("@Acme Fix @Internal") == .failure(.multipleProjects))
        #expect(book.parseInputLine("@Acme") == .failure(.missingDescription))
        #expect(book.parseInputLine("   ") == .failure(.empty))
    }

    @Test func stopIsTheOnlyWord() {
        #expect(book.parseInputLine(" Stop ") == .success(.stop))
        #expect(book.parseInputLine("stop the build") == .success(.start(description: "stop the build", project: nil)))
    }

    // MARK: Submitting

    @Test func submittingStartsTrackingNow() throws {
        try book.submitInputLine("Fix login @Acme")

        let running = try #require(book.runningTimeEntry)
        #expect(running.start == clock.now)
        #expect(running.end == nil)
        #expect(running.activity?.descriptionText == "Fix login")
        #expect(running.activity?.project == acme)
    }

    @Test func theLastFinishedTimeEntryIsNotTheRunningOne() throws {
        #expect(book.lastFinishedTimeEntry == nil)
        for text in ["Email", "Fix login @Acme", "Review"] {
            try book.submitInputLine(text)
            advance(minutes: 10)
        }
        #expect(book.lastFinishedTimeEntry?.activity?.descriptionText == "Fix login")
    }

    @Test func rejectedInputChangesNothing() throws {
        try book.submitInputLine("Email")
        #expect(throws: InputLineRejection.unknownProject("Nope")) { try book.submitInputLine("Fix @Nope") }
        #expect(book.runningTimeEntry?.activity?.descriptionText == "Email")
        #expect(book.activities.count == 1)
    }

    @Test func storesTimesToTheMinute() throws {
        clock.now.addTimeInterval(42)
        try book.submitInputLine("Email")
        #expect(book.runningTimeEntry?.start == Self.monday.addingTimeInterval(9 * 3600))
    }

    @Test func sameDescriptionAndProjectReusesTheActivity() throws {
        try book.submitInputLine("Fix login @Acme")
        advance(minutes: 30)
        try book.submitInputLine("Email")
        advance(minutes: 30)
        try book.submitInputLine("@acme Fix login")

        #expect(book.activities.count == 2)
        let fix = try #require(book.runningTimeEntry?.activity)
        #expect(fix.timeEntries.count == 2)
    }

    @Test func sameDescriptionWithAnotherProjectIsAnotherActivity() throws {
        try book.submitInputLine("Fix login @Acme")
        advance(minutes: 30)
        try book.submitInputLine("Fix login")

        #expect(book.activities.count == 2)
        #expect(book.runningTimeEntry?.activity?.project == nil)
    }

    @Test func startingEndsTheRunningTimeEntryAtThatMoment() throws {
        try book.submitInputLine("Fix login @Acme")
        let first = try #require(book.runningTimeEntry)
        advance(minutes: 45)
        try book.submitInputLine("Email")

        #expect(first.end == clock.now)
        #expect(book.timeEntries.filter { $0.end == nil }.count == 1)
        #expect(book.runningTimeEntry?.activity?.descriptionText == "Email")
    }

    @Test func startingTheRunningActivityAgainKeepsItRunning() throws {
        try book.submitInputLine("Email")
        advance(minutes: 10)
        try book.submitInputLine("Email")

        #expect(book.timeEntries.count == 1)
        #expect(book.runningTimeEntry?.start == clock.now.addingTimeInterval(-600))
    }

    @Test func startAcceptsAChosenActivity() throws {
        try book.start("Fix login", project: acme)
        #expect(book.runningTimeEntry?.activity?.project == acme)
    }

    // MARK: Stopping

    @Test func stopEndsTheRunningTimeEntryNow() throws {
        try book.submitInputLine("Email")
        let entry = try #require(book.runningTimeEntry)
        advance(minutes: 20)
        try book.submitInputLine("stop")

        #expect(book.runningTimeEntry == nil)
        #expect(entry.end == clock.now)
    }

    @Test func stopWhileIdleDoesNothing() throws {
        try book.stopTracking()
        #expect(book.timeEntries.isEmpty)
    }

    @Test func aTimeEntryShorterThanAMinuteIsDiscardedWithItsUnusedActivity() throws {
        try book.submitInputLine("Typo")
        advance(minutes: 0.5)
        try book.submitInputLine("Email")

        #expect(book.timeEntries.count == 1)
        #expect(book.activities.map { $0.descriptionText } == ["Email"])
    }

    @Test func discardingATimeEntryReportsItsActivity() throws {
        var discarded: [DiscardedTimeEntry] = []
        book.onDiscard = { discarded.append($0) }
        try book.submitInputLine("Typo @Acme")
        advance(minutes: 0.5)
        try book.submitInputLine("Email")
        try book.submitInputLine("stop")

        #expect(discarded == [DiscardedTimeEntry(activityDescription: "Typo", projectName: "Acme"),
                              DiscardedTimeEntry(activityDescription: "Email", projectName: nil)])
    }

    @Test func aDiscardedTimeEntryIsShortenedForTheHint() {
        let short = DiscardedTimeEntry(activityDescription: String(repeating: "a", count: 100), projectName: "Acme")
        #expect(short.shortened == short)

        let long = DiscardedTimeEntry(activityDescription: String(repeating: "a", count: 98) + " bcd",
                                      projectName: String(repeating: "p", count: 41)).shortened
        #expect(long.activityDescription == String(repeating: "a", count: 98) + "…")
        #expect(long.projectName == String(repeating: "p", count: 39) + "…")

        let lines = DiscardedTimeEntry(activityDescription: "Fix\nlogin", projectName: nil).shortened
        #expect(lines == DiscardedTimeEntry(activityDescription: "Fix login", projectName: nil))
    }

    @Test func endingATimeEntryOfAMinuteOrMoreReportsNothing() throws {
        var discarded: [DiscardedTimeEntry] = []
        book.onDiscard = { discarded.append($0) }
        try book.submitInputLine("Email")
        advance(minutes: 1)
        try book.submitInputLine("stop")

        #expect(discarded.isEmpty)
    }

    @Test func aClockGoneBackKeepsTheRunningTimeEntry() throws {
        try book.submitInputLine("Deploy @Acme")
        let deploy = try #require(book.runningTimeEntry)
        advance(minutes: 180)
        try book.submitInputLine("Email")
        let email = try #require(book.runningTimeEntry)
        advance(minutes: -60) // the Mac's clock is set back an hour
        try book.stopTracking()

        #expect(book.runningTimeEntry == nil)
        #expect(book.timeEntries.count == 2)
        #expect(email.end == email.start)
        #expect(deploy.end == email.start)
        #expect(book.activities.count == 2)
    }

    // MARK: Today's total

    @Test func todaysTotalRoundsPerProject() throws {
        try book.submitInputLine("Fix login @Acme") // 09:00
        advance(minutes: 52)
        try book.submitInputLine("Email") // 09:52
        advance(minutes: 8)
        try book.stopTracking() // 10:00
        advance(minutes: 60)
        try book.submitInputLine("Review @Acme") // 11:00, running
        advance(minutes: 7)

        // Acme 52 + 7 = 59 → 60; No Project 8 → 15 (grid 15).
        #expect(book.trackedMinutes(onDayOf: clock.now, calendar: Self.utc, roundingGridMinutes: 15) == 75)
        #expect(book.trackedMinutes(onDayOf: clock.now, calendar: Self.utc, roundingGridMinutes: 1) == 67)
    }

    @Test func todaysTotalCountsOnlyTheDaysPart() throws {
        clock.now = Self.monday.addingTimeInterval(-30 * 60) // Sunday 23:30
        try book.submitInputLine("Deploy")
        clock.now = Self.monday.addingTimeInterval(20 * 60) // Monday 00:20
        #expect(book.trackedMinutes(onDayOf: clock.now, calendar: Self.utc, roundingGridMinutes: 1) == 20)
    }

    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
}

/// A clock the tests move by hand.
@MainActor
final class TestClock {
    var now: Date
    init(now: Date) { self.now = now }
}
