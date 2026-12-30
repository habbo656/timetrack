import Foundation
import Testing
@testable import TimetrackCore // only to make saving fail

/// Booking the running Time Entry until a time (ticket #58): until then, nothing stops it by itself.
@MainActor
struct BookingTests {
    static let nine = Date(timeIntervalSinceReferenceDate: 818_899_200 + 9 * 3600) // 2026-12-14 09:00 UTC
    struct DiskFull: Error {}
    let clock = TestClock(now: nine)
    let url = FileManager.default.temporaryDirectory.appending(path: "BookingTests-\(UUID().uuidString).store")
    let book: ProjectBook

    /// "Workshop" runs from 0, booked until 60.
    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        try book.submitInputLine("Workshop")
        try book.book(until: at(60))
    }

    func at(_ minutes: Double) -> Date { Self.nine.addingTimeInterval(minutes * 60) }
    func setClock(_ minutes: Double) { clock.now = at(minutes) }
    func lock(_ minute: Double) { setClock(minute); book.screenLocked() }
    func unlock(_ minute: Double) { setClock(minute); book.screenUnlocked() }
    func sleep(_ minute: Double) { setClock(minute); book.systemWillSleep() }
    func wake(_ minute: Double) { setClock(minute); book.systemDidWake() }
    /// The app's poll.
    func input(_ minute: Double, last: Double) { setClock(minute); book.userInputObserved(lastInputAt: at(last)) }

    func history(_ book: ProjectBook) -> [String] {
        book.timeEntries.map { entry in
            @MainActor func minutes(_ date: Date) -> Int { Int(date.timeIntervalSince(Self.nine) / 60) }
            return "\(entry.activity?.descriptionText ?? "–") \(minutes(entry.start))-\(entry.end.map { "\(minutes($0))" } ?? "")"
        }
    }
    var history: [String] { history(book) }

    /// The pending Away Time as minutes.
    func away(_ book: ProjectBook) -> [Double]? {
        book.pendingAwayTime.map { [$0.start, $0.end].map { $0.timeIntervalSince(Self.nine) / 60 } }
    }
    var away: [Double]? { away(book) }

    // MARK: Booking

    @Test func offersTheNextEightHalfHours() {
        setClock(5 * 60 + 40) // 14:40
        #expect(book.bookingTimes(calendar: TrackingTests.utc) == (0..<8).map { at(6 * 60 + Double($0) * 30) })
        setClock(6 * 60)
        #expect(book.bookingTimes(calendar: TrackingTests.utc).first == at(6 * 60 + 30))
    }

    @Test func offersHalfHoursOfTheLocalClock() throws {
        var kathmandu = Calendar(identifier: .gregorian)
        kathmandu.timeZone = try #require(TimeZone(identifier: "Asia/Kathmandu")) // UTC+5:45
        #expect(book.bookingTimes(calendar: kathmandu).allSatisfy { kathmandu.component(.minute, from: $0) % 30 == 0 })
        #expect(book.bookingTimes(calendar: kathmandu).first == at(15))
    }

    @Test func aBookingCanBeChangedAndRemoved() throws {
        #expect(book.bookedUntil == at(60))
        try book.book(until: at(90))
        #expect(book.bookedUntil == at(90))
        try book.removeBooking()
        #expect(book.bookedUntil == nil)
        #expect(history == ["Workshop 0-"])
        lock(10)
        #expect(history == ["Workshop 0-10"])
    }

    @Test func onlyTheRunningTimeEntryCanBeBookedAndOnlyIntoTheFuture() throws {
        setClock(30)
        try book.book(until: at(30))
        #expect(book.bookedUntil == at(60))
        try book.stopTracking()
        try book.book(until: at(90))
        #expect(book.bookedUntil == nil)
        // Nor does it wait for the next one.
        try book.submitInputLine("Email")
        #expect(book.bookedUntil == nil)
    }

    @Test func aFailedSaveChangesNoBooking() throws {
        book.simulatedSaveFailure = DiskFull()
        #expect(throws: DiskFull.self) { try book.book(until: at(90)) }
        #expect(throws: DiskFull.self) { try book.removeBooking() }
        #expect(throws: DiskFull.self) { try book.stopTracking() }
        book.simulatedSaveFailure = nil
        #expect(book.bookedUntil == at(60))
    }

    // MARK: Until the booked end

    @Test func inactivityDoesNotStopIt() {
        input(59, last: 1)
        #expect(history == ["Workshop 0-"])
        #expect(away == nil)
    }

    @Test func aLockDoesNotStopIt() {
        lock(5)
        input(30, last: 5)
        unlock(50)
        #expect(history == ["Workshop 0-"])
        #expect(away == nil)
        #expect(book.bookedUntil == at(60))
    }

    @Test func sleepDoesNotStopIt() {
        lock(5)
        sleep(6)
        wake(49)
        unlock(50)
        #expect(history == ["Workshop 0-"])
        #expect(away == nil)
    }

    // MARK: Back at the booked end

    @Test func afterwardsItKeepsRunningNormally() {
        lock(5)
        unlock(55)
        input(61, last: 60.5)
        #expect(history == ["Workshop 0-"])
        #expect(book.bookedUntil == nil)
        lock(80)
        unlock(95)
        #expect(away == [80, 95])
    }

    @Test func inactivityCountsFromTheBookedEnd() {
        input(69, last: 40)
        #expect(history == ["Workshop 0-"])
        input(70, last: 40)
        #expect(history == ["Workshop 0-60"])
        input(75, last: 74)
        #expect(away == [60, 74])
    }

    @Test func inactivityAfterLaterInputCountsFromThat() {
        input(80, last: 65)
        #expect(history == ["Workshop 0-65"])
    }

    // MARK: Still away at the booked end

    @Test func whenStillLockedAwayTimeStartsAtTheBookedEnd() {
        lock(5)
        unlock(90)
        #expect(history == ["Workshop 0-60"])
        #expect(away == [60, 90])
    }

    /// So that menu bar, widgets and a later crash do not count more.
    @Test func whileLockedItEndsAtTheBookedEnd() {
        lock(5)
        input(61, last: 5)
        #expect(history == ["Workshop 0-60"])
        #expect(away == nil)
        unlock(90)
        #expect(away == [60, 90])
    }

    @Test func whenStillAsleepAwayTimeStartsAtTheBookedEnd() {
        sleep(5)
        wake(90)
        #expect(history == ["Workshop 0-60"])
        #expect(away == [60, 90])
    }

    @Test func afterWakingLockedTheAwayTimeEndsAtTheUnlock() {
        lock(5)
        sleep(6)
        wake(90)
        #expect(away == nil)
        unlock(95)
        #expect(away == [60, 95])
    }

    /// As after any lock.
    @Test func aShortTimeAfterTheBookedEndIsNotAskedAbout() {
        lock(5)
        unlock(63)
        #expect(history == ["Workshop 0-"])
        #expect(away == nil)
    }

    // MARK: Starting and stopping

    @Test func startingAnotherActivityEndsTheBooking() throws {
        setClock(20)
        try book.submitInputLine("Email")
        #expect(history == ["Workshop 0-20", "Email 20-"])
        #expect(book.bookedUntil == nil)
        lock(30)
        #expect(history == ["Workshop 0-20", "Email 20-30"])
    }

    @Test func startingTheSameActivityKeepsTheBooking() throws {
        setClock(20)
        try book.submitInputLine("Workshop")
        #expect(book.bookedUntil == at(60))
    }

    @Test func stoppingEndsTheBooking() throws {
        setClock(20)
        try book.stopTracking()
        #expect(history == ["Workshop 0-20"])
        #expect(book.bookedUntil == nil)
    }

    @Test func undoingTheDeletionBringsTheBookingBack() throws {
        setClock(20)
        let running = try #require(book.runningTimeEntry)
        let undo = try #require(try book.recordingUndo { try book.delete(running) })
        #expect(book.bookedUntil == nil)
        try book.undo(undo)
        #expect(book.bookedUntil == at(60))
    }

    // MARK: Meetings

    @Test func aCallDuringTheBookingIsNotTrackedByItself() {
        for (minute, isActive) in [(10.0, true), (11, true), (70, true), (75, false)] {
            setClock(minute)
            book.callObserved(isActive: isActive, placeholder: "Teams meeting")
        }
        #expect(history == ["Workshop 0-"])
        // But it still shows that the user is there.
        input(80, last: 1)
        #expect(history == ["Workshop 0-"])
        input(85, last: 1)
        #expect(history == ["Workshop 0-75"])
    }

    func call(_ minute: Double, isActive: Bool) {
        setClock(minute)
        book.callObserved(isActive: isActive, placeholder: "Teams meeting")
    }

    @Test func removingTheBookingTracksTheCallAgain() throws {
        call(10, isActive: true)
        call(11, isActive: true)
        try book.removeBooking()
        call(12, isActive: true)
        call(30, isActive: false)
        #expect(history == ["Workshop 0-10", "Teams meeting 10-30", "Workshop 30-"])
    }

    @Test func aMeetingNoLongerBookedEndsWithItsCall() throws {
        try book.removeBooking()
        call(10, isActive: true)
        call(11, isActive: true)
        try book.book(until: at(60))
        try book.removeBooking()
        call(30, isActive: false)
        #expect(history == ["Workshop 0-10", "Teams meeting 10-30", "Workshop 30-"])
    }

    @Test func theReportCountsTheBookedTimeEntryUpToNow() {
        setClock(20)
        #expect(book.trackedMinutes(onDayOf: clock.now, calendar: TrackingTests.utc, roundingGridMinutes: 1) == 20)
    }

    @Test func aBookedMeetingGoesOnAfterItsCall() throws {
        var asked = 0
        book.onMeetingEnded = { _ in asked += 1 }
        try book.removeBooking()
        for minute in [10.0, 11] {
            setClock(minute)
            book.callObserved(isActive: true, placeholder: "Teams meeting")
        }
        #expect(history == ["Workshop 0-10", "Teams meeting 10-"])
        try book.book(until: at(60))
        setClock(30)
        book.callObserved(isActive: false, placeholder: "Teams meeting")
        #expect(history == ["Workshop 0-10", "Teams meeting 10-"])
        #expect(book.bookedUntil == at(60))
        // What it was about is asked all the same.
        #expect(asked == 1)
    }

    @Test func aCallWhileLockedPastTheBookedEndCounts() {
        setClock(50)
        book.callObserved(isActive: true, placeholder: "Teams meeting")
        lock(55)
        input(65, last: 55)
        #expect(history == ["Workshop 0-"])
        setClock(70)
        book.callObserved(isActive: false, placeholder: "Teams meeting")
        #expect(history == ["Workshop 0-70"])
    }

    // MARK: Crash, shutdown and restart

    /// Runs "Workshop" booked until 60 on a stored book, last alive at `lastAlive`, and launches again.
    func relaunch(lastAlive: Double, at launch: Double) throws -> ProjectBook {
        let clock = clock
        setClock(0)
        let first = try ProjectBook(url: url, clock: { clock.now })
        try first.submitInputLine("Workshop")
        try first.book(until: at(60))
        setClock(lastAlive)
        first.recordHeartbeat()
        setClock(launch)
        let second = try ProjectBook(url: url, clock: { clock.now })
        second.appLaunched()
        return second
    }

    @Test func afterARestartDuringTheBookingItRunsOn() throws {
        let book = try relaunch(lastAlive: 10, at: 40)
        #expect(history(book) == ["Workshop 0-"])
        #expect(away(book) == nil)
        #expect(book.bookedUntil == at(60))
    }

    @Test func afterARestartLaterAwayTimeStartsAtTheBookedEnd() throws {
        let book = try relaunch(lastAlive: 10, at: 90)
        #expect(history(book) == ["Workshop 0-60"])
        #expect(away(book) == [60, 90])
    }

    @Test func aCrashAfterTheBookedEndCountsFromTheLastHeartbeat() throws {
        let book = try relaunch(lastAlive: 70, at: 90)
        #expect(history(book) == ["Workshop 0-70"])
        #expect(away(book) == [70, 90])
    }

    /// The booking came from the same wrong clock.
    @Test func aBookingFromAClockThatWasAheadTellsNothing() throws {
        let book = try relaunch(lastAlive: 55, at: 50)
        #expect(history(book) == ["Workshop 0-0"])
        #expect(away(book) == [0, 50])
        try book.resolveAwayTime(.lastActivity, thenTracking: true)
        #expect(history(book) == ["Workshop 0-"])
        #expect(book.bookedUntil == nil)
    }
}
