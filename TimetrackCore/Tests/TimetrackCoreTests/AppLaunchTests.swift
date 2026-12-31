import Foundation
import Testing
import TimetrackCore

/// Crash and shutdown recovery (spec #5, stories 19 and 25; ticket #19): the app persists a heartbeat while it
/// runs; launching again with a running Time Entry ends it at the last heartbeat and asks about the gap.
/// Each "run" opens its own `ProjectBook` on the same store file, as a relaunched app does.
@MainActor
final class AppLaunchTests {
    static let nine = Date(timeIntervalSinceReferenceDate: 818_899_200 + 9 * 3600) // 2026-12-14 09:00 UTC
    let clock = TestClock(now: nine)
    let url: URL

    init() {
        url = FileManager.default.temporaryDirectory
            .appending(path: "AppLaunchTests-\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: "Timetrack.store")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    func at(_ minutes: Double) -> Date { Self.nine.addingTimeInterval(minutes * 60) }
    func setClock(_ minutes: Double) { clock.now = at(minutes) }

    /// Opens the store as a freshly launched app does, without sending the launch event.
    func openBook() throws -> ProjectBook {
        let clock = clock
        return try ProjectBook(url: url, clock: { clock.now })
    }

    /// A first run that tracks "Fix login" from 09:00, records heartbeats up to `lastHeartbeat` minutes and crashes.
    func runThatCrashes(lastHeartbeat: Double) throws {
        let book = try openBook()
        book.appLaunched()
        try book.submitInputLine("Fix login")
        var minute = 0.0
        while minute <= lastHeartbeat {
            setClock(minute)
            book.recordHeartbeat()
            minute += 1
        }
    }

    @Test func launchAfterACrashEndsTheRunningTimeEntryAtTheLastHeartbeat() throws {
        try runThatCrashes(lastHeartbeat: 42.5)
        setClock(70)
        let book = try openBook()
        book.appLaunched()

        #expect(book.runningTimeEntry == nil)
        let entry = try #require(book.timeEntries.first)
        #expect(entry.start == at(0))
        #expect(entry.end == at(42))
    }

    @Test func launchAfterACrashAsksAboutTheGapUntilTheLaunch() throws {
        try runThatCrashes(lastHeartbeat: 42)
        setClock(70.5)
        let book = try openBook()
        book.appLaunched()

        let away = try #require(book.pendingAwayTime)
        #expect(away.start == at(42))
        #expect(away.end == at(70))
        #expect(away.lastActivity.descriptionText == "Fix login")
    }

    @Test func theGapAfterACrashResolvesLikeAwayTimeAfterALock() throws {
        try runThatCrashes(lastHeartbeat: 42)
        setClock(70)
        let book = try openBook()
        book.appLaunched()
        setClock(71)
        try book.resolveAwayTime(.lastActivity, thenTracking: true)

        #expect(book.pendingAwayTime == nil)
        let entry = try #require(book.runningTimeEntry)
        #expect(entry.start == at(0))
        #expect(book.timeEntries.count == 1)
    }

    @Test func aShortGapAfterACrashIsAskedAboutToo() throws {
        try runThatCrashes(lastHeartbeat: 42)
        setClock(44)
        let book = try openBook()
        book.appLaunched()
        #expect(book.pendingAwayTime?.minutes == 2)
    }

    @Test func relaunchWithinTheMinuteOfTheLastHeartbeatKeepsTracking() throws {
        try runThatCrashes(lastHeartbeat: 42)
        setClock(42.9)
        let book = try openBook()
        book.appLaunched()
        #expect(book.runningTimeEntry?.start == at(0))
        #expect(book.pendingAwayTime == nil)
    }

    @Test func launchWhileIdleAsksNothing() throws {
        let first = try openBook()
        first.appLaunched()
        try first.submitInputLine("Fix login")
        setClock(30)
        try first.stopTracking()
        setClock(90)
        let book = try openBook()
        book.appLaunched()
        #expect(book.pendingAwayTime == nil)
        #expect(book.timeEntries.first?.end == at(30))
    }

    @Test func aRunningTimeEntryStartedAfterTheLastHeartbeatIsAskedAboutFromItsStart() throws {
        try runThatCrashes(lastHeartbeat: 42)
        let first = try openBook()
        setClock(50)
        try first.submitInputLine("Review PR") // ends "Fix login" at 50, crashes before the next heartbeat
        setClock(80)
        let book = try openBook()
        var discarded: DiscardedTimeEntry?
        book.onDiscard = { discarded = $0 }
        book.appLaunched()

        #expect(book.runningTimeEntry == nil)
        #expect(discarded == nil)
        let away = try #require(book.pendingAwayTime)
        #expect(away.start == at(50))
        #expect(away.end == at(80))
        #expect(away.lastActivity.descriptionText == "Review PR")
        try book.resolveAwayTime(.lastActivity, thenTracking: false)
        #expect(book.timeEntries.last?.start == at(50))
        #expect(book.timeEntries.last?.end == at(80))
    }

    @Test func theHeartbeatOfTheNewRunCountsForTheNextLaunch() throws {
        try runThatCrashes(lastHeartbeat: 42)
        setClock(70)
        let second = try openBook()
        second.appLaunched()
        try second.resolveAwayTime(.discard, thenTracking: true) // "Fix login" runs again from 70
        setClock(75)
        second.recordHeartbeat()
        setClock(100)
        let book = try openBook()
        book.appLaunched()

        let away = try #require(book.pendingAwayTime)
        #expect(away.start == at(75))
        #expect(away.end == at(100))
    }

    // MARK: A clock that was ahead

    /// A run whose clock is years ahead records a heartbeat.
    func recordHeartbeatInTheFuture() throws {
        setClock(4 * 365 * 24 * 60)
        try openBook().recordHeartbeat()
        setClock(0)
    }

    @Test func afterTheClockIsCorrectedTheNextHeartbeatHoldsTheCurrentTime() throws {
        try recordHeartbeatInTheFuture()
        try runThatCrashes(lastHeartbeat: 60)
        setClock(24 * 60)
        let book = try openBook()
        book.appLaunched()

        #expect(book.runningTimeEntry == nil)
        #expect(book.pendingAwayTime?.start == at(60))
        #expect(book.pendingAwayTime?.end == at(24 * 60))
    }

    @Test func aHeartbeatInTheFutureDoesNotSuppressTheQuestion() throws {
        setClock(0)
        try openBook().submitInputLine("Fix login")
        try recordHeartbeatInTheFuture()
        setClock(24 * 60)
        let book = try openBook()
        book.appLaunched()

        #expect(book.runningTimeEntry == nil)
        let away = try #require(book.pendingAwayTime)
        #expect(away.start == at(0)) // when the app last ran is unknown
        #expect(away.end == at(24 * 60))
        try book.resolveAwayTime(.lastActivity, thenTracking: false)
        #expect(book.timeEntries.map(\.end) == [at(24 * 60)])
    }

    @Test func aHeartbeatSecondsAheadKeepsTracking() throws {
        try runThatCrashes(lastHeartbeat: 42)
        setClock(41.5)
        let book = try openBook()
        book.appLaunched()
        #expect(book.runningTimeEntry?.start == at(0))
    }
}
