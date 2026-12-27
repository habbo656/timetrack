import Foundation
import Testing
import TimetrackCore

/// Away Time (spec #5, stories 17–23; ticket #18): inactivity, screen lock and sleep end the running Time Entry,
/// and the user's return either extends it or leaves Away Time to resolve. Driven as system events at
/// controlled clock times.
@MainActor
struct AwayTimeTests {
    static let nine = Date(timeIntervalSinceReferenceDate: 818_899_200 + 9 * 3600) // 2026-12-14 09:00 UTC
    let clock = TestClock(now: nine)
    let book: ProjectBook
    let acme: Project

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
    }

    func at(_ minutes: Double) -> Date { Self.nine.addingTimeInterval(minutes * 60) }
    func setClock(_ minutes: Double) { clock.now = at(minutes) }

    /// "Fix login @Acme" tracks from 09:00.
    func startFixLogin() throws -> TimeEntry {
        try book.submitInputLine("Fix login @Acme")
        return try #require(book.runningTimeEntry)
    }

    // MARK: Inactivity

    @Test func inactivityBeyondTheThresholdEndsTheTimeEntryAtTheLastInput() throws {
        let entry = try startFixLogin()
        setClock(40)
        book.userInputObserved(lastInputAt: at(29.5))

        #expect(book.runningTimeEntry == nil)
        #expect(entry.end == at(29))
    }

    @Test func inactivityWithinTheThresholdKeepsTracking() throws {
        _ = try startFixLogin()
        setClock(39)
        book.userInputObserved(lastInputAt: at(29.5))
        #expect(book.runningTimeEntry != nil)
    }

    @Test func inactivityThresholdIsConfigurable() throws {
        #expect(book.inactivityMinutes == 10)
        try book.setInactivityMinutes(3)
        _ = try startFixLogin()
        setClock(33)
        book.userInputObserved(lastInputAt: at(29.5))
        #expect(book.runningTimeEntry == nil)
    }

    @Test func returnAfterInactivityLeavesAwayTimeFromTheLastInputToTheReturn() throws {
        _ = try startFixLogin()
        setClock(40)
        book.userInputObserved(lastInputAt: at(29.5))
        #expect(book.pendingAwayTime == nil) // not back yet
        setClock(52)
        book.userInputObserved(lastInputAt: at(51.5))

        let away = try #require(book.pendingAwayTime)
        #expect(away.start == at(29))
        #expect(away.end == at(51))
        #expect(away.lastActivity.descriptionText == "Fix login")
        #expect(book.runningTimeEntry == nil)
    }

    @Test func shortInactivityIsNeverExtendedWithoutAsking() throws {
        try book.setInactivityMinutes(2)
        _ = try startFixLogin()
        setClock(33)
        book.userInputObserved(lastInputAt: at(30))
        setClock(34)
        book.userInputObserved(lastInputAt: at(34))
        #expect(book.pendingAwayTime?.minutes == 4)
    }

    @Test func nothingHappensWhileIdle() throws {
        setClock(40)
        book.userInputObserved(lastInputAt: at(1))
        book.screenLocked()
        setClock(60)
        book.screenUnlocked()
        #expect(book.pendingAwayTime == nil)
        #expect(book.timeEntries.isEmpty)
    }

    // MARK: Lock and sleep

    @Test func screenLockEndsTheTimeEntryAtTheLock() throws {
        let entry = try startFixLogin()
        setClock(30.5)
        book.screenLocked()
        #expect(book.runningTimeEntry == nil)
        #expect(entry.end == at(30))
    }

    @Test func sleepEndsTheTimeEntryAtTheSleep() throws {
        let entry = try startFixLogin()
        setClock(45)
        book.systemWillSleep()
        #expect(entry.end == at(45))
    }

    @Test func inputWhileLockedIsNoReturn() throws {
        _ = try startFixLogin()
        setClock(30)
        book.screenLocked()
        setClock(50)
        book.userInputObserved(lastInputAt: at(49)) // typing the password
        #expect(book.pendingAwayTime == nil)
        setClock(51)
        book.screenUnlocked()
        #expect(book.pendingAwayTime?.end == at(51))
    }

    @Test func shortAwayTimeAfterLockExtendsTheTimeEntryWithoutAsking() throws {
        let entry = try startFixLogin()
        setClock(30)
        book.screenLocked()
        setClock(34.9)
        book.screenUnlocked()

        #expect(book.pendingAwayTime == nil)
        #expect(book.runningTimeEntry == entry)
        #expect(book.timeEntries.count == 1)
    }

    @Test func shortAwayTimeAfterSleepExtendsTheTimeEntryWithoutAsking() throws {
        let entry = try startFixLogin()
        setClock(30)
        book.systemWillSleep()
        setClock(32)
        book.systemDidWake()
        #expect(book.runningTimeEntry == entry)
    }

    @Test func awayTimeOfTheShortThresholdOrLongerAsks() throws {
        _ = try startFixLogin()
        setClock(30)
        book.screenLocked()
        setClock(35)
        book.screenUnlocked()

        let away = try #require(book.pendingAwayTime)
        #expect(away.start == at(30))
        #expect(away.end == at(35))
        #expect(book.runningTimeEntry == nil)
    }

    @Test func shortAwayThresholdIsConfigurable() throws {
        #expect(book.shortAwayMinutes == 5)
        try book.setShortAwayMinutes(0)
        _ = try startFixLogin()
        setClock(30)
        book.screenLocked()
        setClock(31)
        book.screenUnlocked()
        #expect(book.pendingAwayTime?.minutes == 1)
    }

    @Test func sleepWhileLockedReturnsOnlyAtTheUnlock() throws {
        _ = try startFixLogin()
        setClock(30)
        book.screenLocked()
        setClock(31)
        book.systemWillSleep()
        setClock(60)
        book.systemDidWake()
        #expect(book.pendingAwayTime == nil)
        setClock(61)
        book.screenUnlocked()

        let away = try #require(book.pendingAwayTime)
        #expect(away.start == at(30))
        #expect(away.end == at(61))
    }

    @Test func lockAfterInactivityKeepsTheAwayTimeFromTheLastInput() throws {
        _ = try startFixLogin()
        setClock(40)
        book.userInputObserved(lastInputAt: at(29))
        setClock(45)
        book.screenLocked() // screen saver
        setClock(47)
        book.screenUnlocked()

        let away = try #require(book.pendingAwayTime)
        #expect(away.start == at(29))
        #expect(away.end == at(47))
    }

    @Test func pollingTheSameInputAgainIsNoReturn() throws {
        _ = try startFixLogin()
        setClock(40)
        book.userInputObserved(lastInputAt: at(29.5))
        setClock(40.25)
        book.userInputObserved(lastInputAt: at(29.5).addingTimeInterval(0.000_001)) // measured microseconds later
        #expect(book.pendingAwayTime == nil)
    }

    // MARK: Leaving within the first minute

    /// Tracks "Fix login" from 09:00, leaves 40 seconds later and is back at 10:00.
    func leaveWithinTheFirstMinute(bySleep: Bool = false) throws {
        _ = try startFixLogin()
        setClock(40.0 / 60)
        if bySleep { book.systemWillSleep() } else { book.screenLocked() }
        #expect(book.runningTimeEntry == nil)
        setClock(60)
        if bySleep { book.systemDidWake() } else { book.screenUnlocked() }
    }

    @Test(arguments: [false, true]) func leavingWithinTheFirstMinuteIsAskedAbout(bySleep: Bool) throws {
        var discarded = 0
        book.onDiscard = { _ in discarded += 1 }
        try leaveWithinTheFirstMinute(bySleep: bySleep)
        let away = try #require(book.pendingAwayTime)
        #expect(away.start == at(0))
        #expect(away.end == at(60))
        #expect(away.lastActivity.descriptionText == "Fix login")

        try book.resolveAwayTime(.lastActivity, thenTracking: true)
        #expect(book.runningTimeEntry?.start == at(0))
        #expect(discarded == 0)
    }

    @Test func aShortLockWithinTheFirstMinuteKeepsTracking() throws {
        let entry = try startFixLogin()
        setClock(0.5)
        book.screenLocked()
        setClock(2)
        book.screenUnlocked()
        #expect(book.runningTimeEntry == entry)
    }

    @Test func discardingTheAwayTimeDiscardsATimeEntryWithoutLength() throws {
        var discarded: [String] = []
        book.onDiscard = { discarded.append($0.activityDescription) }
        try leaveWithinTheFirstMinute()
        try book.resolveAwayTime(.discard, thenTracking: false)
        #expect(book.timeEntries.isEmpty)
        #expect(book.activities.isEmpty)
        #expect(discarded == ["Fix login"])
    }

    @Test func discardingTheAwayTimeAndKeepingTrackingKeepsTheActivity() throws {
        try leaveWithinTheFirstMinute()
        try book.resolveAwayTime(.discard, thenTracking: true)
        #expect(book.timeEntries.map(\.start) == [at(60)])
        #expect(book.runningTimeEntry?.activity?.descriptionText == "Fix login")
    }

    @Test func anotherActivityReplacesATimeEntryWithoutLength() throws {
        try leaveWithinTheFirstMinute()
        try book.resolveAwayTime(.activity(description: "Meeting", project: nil), thenTracking: false)
        #expect(book.timeEntries.map { $0.activity?.descriptionText } == ["Meeting"])
        #expect(book.activities.count == 1)
    }

    @Test(arguments: ["Email", "stop", "Fix login @Acme"])
    func startingOrStoppingByHandDiscardsATimeEntryWithoutLength(input: String) throws {
        try leaveWithinTheFirstMinute()
        try book.submitInputLine(input)
        #expect(book.pendingAwayTime == nil)
        #expect(book.timeEntries.map(\.start) == (input == "stop" ? [] : [at(60)]))
        #expect(book.activities.count == (input == "stop" ? 0 : 1))
    }

    // MARK: Leaving again before answering

    @Test func lockWhileTheQuestionWaitsExtendsTheAwayTimeToTheLatestReturn() throws {
        let entry = try awayHalfAnHour()
        book.screenLocked()
        #expect(book.pendingAwayTime == nil) // away again
        setClock(240)
        book.screenUnlocked()

        let away = try #require(book.pendingAwayTime)
        #expect(away.start == at(30))
        #expect(away.end == at(240))
        try book.resolveAwayTime(.discard, thenTracking: true)
        #expect(entry.end == at(30))
        #expect(book.runningTimeEntry?.start == at(240))
    }

    @Test func sleepWhileTheQuestionWaitsExtendsTheAwayTimeToTheLatestReturn() throws {
        _ = try awayHalfAnHour()
        book.systemWillSleep()
        setClock(240)
        book.systemDidWake()
        #expect(book.pendingAwayTime?.start == at(30))
        #expect(book.pendingAwayTime?.end == at(240))
    }

    @Test func inactivityWhileTheQuestionWaitsExtendsTheAwayTimeToTheLatestReturn() throws {
        _ = try awayHalfAnHour()
        book.userInputObserved(lastInputAt: at(61))
        #expect(book.pendingAwayTime?.end == at(60)) // still there
        setClock(71)
        book.userInputObserved(lastInputAt: at(61))
        #expect(book.pendingAwayTime == nil)
        setClock(240)
        book.userInputObserved(lastInputAt: at(239.9))
        #expect(book.pendingAwayTime?.start == at(30))
        #expect(book.pendingAwayTime?.end == at(239))
    }

    @Test func leavingAgainBrieflyIsAskedAboutToo() throws {
        try book.setInactivityMinutes(1)
        _ = try startFixLogin()
        setClock(31)
        book.userInputObserved(lastInputAt: at(30))
        setClock(32)
        book.userInputObserved(lastInputAt: at(32)) // two minutes of inactivity: asked
        book.screenLocked()
        setClock(33)
        book.screenUnlocked()
        #expect(book.pendingAwayTime?.minutes == 3) // under the short threshold, but not extended without asking
        #expect(book.runningTimeEntry == nil)
    }

    @Test func leavingRepeatedlyKeepsTheStartOfTheAwayTime() throws {
        _ = try awayHalfAnHour()
        for minutes in [90.0, 120, 150] {
            book.screenLocked()
            setClock(minutes)
            book.screenUnlocked()
        }
        #expect(book.pendingAwayTime?.start == at(30))
        #expect(book.pendingAwayTime?.end == at(150))
    }

    // MARK: Resolving

    /// Locked from 09:30 to 10:00, back at 10:00, answering at 10:02.
    func awayHalfAnHour() throws -> TimeEntry {
        let entry = try startFixLogin()
        setClock(30)
        book.screenLocked()
        setClock(60)
        book.screenUnlocked()
        setClock(62)
        return entry
    }

    @Test func assigningToTheLastActivityExtendsItsTimeEntryAndKeepsTracking() throws {
        let entry = try awayHalfAnHour()
        try book.resolveAwayTime(.lastActivity, thenTracking: true)

        #expect(book.pendingAwayTime == nil)
        #expect(book.runningTimeEntry == entry)
        #expect(entry.start == at(0))
        #expect(book.timeEntries.count == 1)
    }

    @Test func assigningToTheLastActivityAndStoppingEndsAtTheReturn() throws {
        let entry = try awayHalfAnHour()
        try book.resolveAwayTime(.lastActivity, thenTracking: false)

        #expect(book.runningTimeEntry == nil)
        #expect(entry.end == at(60))
    }

    @Test func assigningToANewActivityTracksItFromTheAwayTimeOn() throws {
        _ = try awayHalfAnHour()
        try book.resolveAwayTime(.activity(description: "Coffee with Bob", project: nil), thenTracking: true)

        let running = try #require(book.runningTimeEntry)
        #expect(running.activity?.descriptionText == "Coffee with Bob")
        #expect(running.start == at(30))
        #expect(book.timeEntries.count == 2)
    }

    @Test func assigningToAnActivityAndStoppingEndsAtTheReturn() throws {
        _ = try awayHalfAnHour()
        try book.resolveAwayTime(.activity(description: "Meeting", project: acme), thenTracking: false)

        let meeting = try #require(book.timeEntries.last)
        #expect(meeting.activity?.descriptionText == "Meeting")
        #expect(meeting.activity?.project == acme)
        #expect(meeting.start == at(30))
        #expect(meeting.end == at(60))
        #expect(book.runningTimeEntry == nil)
    }

    @Test func choosingTheExistingLastActivityCountsAsTheLastActivity() throws {
        let entry = try awayHalfAnHour()
        try book.resolveAwayTime(.activity(description: "Fix login", project: acme), thenTracking: true)
        #expect(book.runningTimeEntry == entry)
        #expect(book.timeEntries.count == 1)
    }

    @Test func discardingLeavesTheAwayTimeUntrackedAndResumesTheLastActivityAtTheReturn() throws {
        let entry = try awayHalfAnHour()
        try book.resolveAwayTime(.discard, thenTracking: true)

        #expect(entry.end == at(30))
        let running = try #require(book.runningTimeEntry)
        #expect(running.activity == entry.activity)
        #expect(running.start == at(60))
    }

    @Test func discardingAndStoppingTracksNothing() throws {
        let entry = try awayHalfAnHour()
        try book.resolveAwayTime(.discard, thenTracking: false)
        #expect(entry.end == at(30))
        #expect(book.runningTimeEntry == nil)
        #expect(book.timeEntries.count == 1)
    }

    @Test func startingByHandWhileAwayDiscardsTheAwayTime() throws {
        _ = try startFixLogin()
        setClock(30)
        book.screenLocked()
        setClock(60)
        try book.submitInputLine("Email")
        #expect(book.pendingAwayTime == nil)
        setClock(61)
        book.screenUnlocked()
        #expect(book.pendingAwayTime == nil)
        #expect(book.runningTimeEntry?.activity?.descriptionText == "Email")
    }

    @Test func thresholdsPersistAcrossReopening() throws {
        let url = URL.temporaryDirectory.appending(path: "AwayTimeTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let book = try ProjectBook(url: url)
            try book.setInactivityMinutes(15)
            try book.setShortAwayMinutes(2)
        }
        let reopened = try ProjectBook(url: url)
        #expect(reopened.inactivityMinutes == 15)
        #expect(reopened.shortAwayMinutes == 2)
    }
}
