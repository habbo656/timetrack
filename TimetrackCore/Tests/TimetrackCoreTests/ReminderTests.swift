import Foundation
import Testing
import TimetrackCore

/// The no-timer reminder (spec #5, stories 26–27; ticket #20): after `reminderDelayMinutes` of user activity with
/// nothing running a reminder is due, then every `reminderIntervalMinutes`. Driven as polled user input at
/// controlled clock times.
@MainActor
struct ReminderTests {
    static let nine = Date(timeIntervalSinceReferenceDate: 818_899_200 + 9 * 3600) // 2026-12-14 09:00 UTC
    let clock = TestClock(now: nine)
    let book: ProjectBook

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
    }

    func at(_ minutes: Double) -> Date { Self.nine.addingTimeInterval(minutes * 60) }

    /// The app polls the idle time: at each minute in `minutes`, the user's last input was just now.
    func workWithoutTracking(_ minutes: ClosedRange<Int>) {
        for minute in minutes {
            clock.now = at(Double(minute))
            book.userInputObserved(lastInputAt: at(Double(minute)))
        }
    }

    @Test func reminderIsDueAfterTenMinutesOfActivityWithNothingRunning() {
        workWithoutTracking(0...9)
        #expect(!book.isNoTimerReminderDue)
        workWithoutTracking(10...10)
        #expect(book.isNoTimerReminderDue)
    }

    @Test func noReminderWhileTracking() throws {
        try book.submitInputLine("Fix login")
        workWithoutTracking(0...40)
        #expect(!book.isNoTimerReminderDue)
    }

    @Test func stoppingStartsTheStretchOfActivity() throws {
        workWithoutTracking(0...5)
        try book.submitInputLine("Fix login")
        clock.now = at(8)
        try book.stopTracking()
        workWithoutTracking(9...17)
        #expect(!book.isNoTimerReminderDue)
        workWithoutTracking(18...18)
        #expect(book.isNoTimerReminderDue)
    }

    @Test func shownReminderIsDueAgainEveryThirtyMinutes() {
        workWithoutTracking(0...10)
        book.noTimerReminderShown()
        #expect(!book.isNoTimerReminderDue)
        workWithoutTracking(11...39)
        #expect(!book.isNoTimerReminderDue)
        workWithoutTracking(40...40)
        #expect(book.isNoTimerReminderDue)
        book.noTimerReminderShown()
        workWithoutTracking(41...69)
        #expect(!book.isNoTimerReminderDue)
        workWithoutTracking(70...70)
        #expect(book.isNoTimerReminderDue)
    }

    @Test func startingTrackingEndsTheRepeats() throws {
        workWithoutTracking(0...10)
        book.noTimerReminderShown()
        try book.submitInputLine("Fix login")
        clock.now = at(20)
        try book.stopTracking()
        workWithoutTracking(21...29)
        #expect(!book.isNoTimerReminderDue)
        workWithoutTracking(30...30)
        #expect(book.isNoTimerReminderDue)
    }

    @Test func inactivityEndsTheStretchOfActivity() {
        workWithoutTracking(0...5)
        clock.now = at(16)
        book.userInputObserved(lastInputAt: at(5)) // idle for the inactivity threshold
        #expect(!book.isNoTimerReminderDue)
        workWithoutTracking(17...26)
        #expect(!book.isNoTimerReminderDue)
        workWithoutTracking(27...27)
        #expect(book.isNoTimerReminderDue)
    }

    @Test func screenLockEndsTheStretchOfActivity() {
        workWithoutTracking(0...8)
        book.screenLocked()
        clock.now = at(12)
        book.screenUnlocked()
        workWithoutTracking(12...21)
        #expect(!book.isNoTimerReminderDue)
        workWithoutTracking(22...22)
        #expect(book.isNoTimerReminderDue)
    }

    @Test func sleepEndsTheStretchOfActivity() {
        workWithoutTracking(0...8)
        book.systemWillSleep()
        clock.now = at(12)
        book.systemDidWake()
        workWithoutTracking(12...21)
        #expect(!book.isNoTimerReminderDue)
    }

    @Test func noReminderWhilePendingAwayTimeWaitsForAnAnswer() throws {
        try book.submitInputLine("Fix login")
        clock.now = at(5)
        book.screenLocked()
        clock.now = at(30)
        book.screenUnlocked()
        #expect(book.pendingAwayTime != nil)
        workWithoutTracking(30...60)
        #expect(!book.isNoTimerReminderDue)
    }

    @Test func discardingAwayTimeAndStoppingStartsTheStretch() throws {
        try book.submitInputLine("Fix login")
        clock.now = at(5)
        book.screenLocked()
        clock.now = at(30)
        book.screenUnlocked()
        workWithoutTracking(30...35)
        try book.resolveAwayTime(.discard, thenTracking: false)
        workWithoutTracking(36...45)
        #expect(!book.isNoTimerReminderDue)
        workWithoutTracking(46...46)
        #expect(book.isNoTimerReminderDue)
    }

    // MARK: Settings

    @Test func delayAndIntervalAreConfigurable() throws {
        #expect(book.isReminderOn)
        #expect(book.reminderDelayMinutes == 10)
        #expect(book.reminderIntervalMinutes == 30)
        try book.setReminderDelayMinutes(3)
        try book.setReminderIntervalMinutes(5)
        workWithoutTracking(0...2)
        #expect(!book.isNoTimerReminderDue)
        workWithoutTracking(3...3)
        #expect(book.isNoTimerReminderDue)
        book.noTimerReminderShown()
        workWithoutTracking(4...7)
        #expect(!book.isNoTimerReminderDue)
        workWithoutTracking(8...8)
        #expect(book.isNoTimerReminderDue)
    }

    @Test func switchedOffNoReminderIsDue() throws {
        try book.setReminderOn(false)
        workWithoutTracking(0...60)
        #expect(!book.isNoTimerReminderDue)
    }

    @Test func reminderSettingsPersistAcrossReopening() throws {
        let url = URL.temporaryDirectory.appending(path: "ReminderTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let book = try ProjectBook(url: url)
            try book.setReminderOn(false)
            try book.setReminderDelayMinutes(15)
            try book.setReminderIntervalMinutes(45)
        }
        let reopened = try ProjectBook(url: url)
        #expect(!reopened.isReminderOn)
        #expect(reopened.reminderDelayMinutes == 15)
        #expect(reopened.reminderIntervalMinutes == 45)
    }
}
