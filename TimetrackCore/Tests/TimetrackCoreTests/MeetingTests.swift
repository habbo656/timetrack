import Foundation
import Testing
@testable import TimetrackCore // only to make saving fail

/// Meetings tracked by themselves (ticket #46): the app polls whether a call uses the microphone.
@MainActor
struct MeetingTests {
    static let nine = Date(timeIntervalSinceReferenceDate: 818_899_200 + 9 * 3600) // 2026-12-14 09:00 UTC
    struct DiskFull: Error {}
    @MainActor final class Ended { var meetings: [String] = []; var interrupted: [String?] = [] }
    let clock = TestClock(now: nine)
    let book: ProjectBook
    let ended = Ended()

    init() throws {
        let clock = clock, ended = ended
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        book.onMeetingEnded = { ended.meetings.append($0.activity?.descriptionText ?? "–"); ended.interrupted.append($1?.descriptionText) }
    }

    func at(_ minutes: Double) -> Date { Self.nine.addingTimeInterval(minutes * 60) }

    /// Every Time Entry as "Fix login @Acme 0-30", the running one without an end, by start.
    var history: [String] {
        book.timeEntries.map { entry in
            @MainActor func minutes(_ date: Date) -> Int { Int(date.timeIntervalSince(Self.nine) / 60) }
            return "\(entry.activity.map(book.inputText) ?? "–") \(minutes(entry.start))-\(entry.end.map { "\(minutes($0))" } ?? "")"
        }
    }

    func observe(_ minute: Double, isActive: Bool) {
        clock.now = at(minute)
        book.callObserved(isActive: isActive, placeholder: "Teams meeting")
    }

    /// A call between these minutes, polled at its start, after 30 seconds and at its end.
    func call(_ start: Double, _ end: Double) {
        observe(start, isActive: true)
        observe(start + 0.5, isActive: true)
        observe(end, isActive: false)
    }

    func submit(_ minute: Double, _ text: String) throws {
        clock.now = at(minute)
        try book.submitInputLine(text)
    }

    func input(_ minute: Double, last: Double) {
        clock.now = at(minute)
        book.userInputObserved(lastInputAt: at(last))
    }

    func lock(_ minute: Double) { clock.now = at(minute); book.screenLocked() }
    func unlock(_ minute: Double) { clock.now = at(minute); book.screenUnlocked() }

    /// It would bring back what the user has just undone.
    @Test func anUndoneTimeEntryDoesNotContinueAfterTheMeeting() throws {
        clock.now = at(0)
        let undo = try #require(try book.recordingUndo { try book.submitInputLine("Fix login @Acme") })
        observe(10, isActive: true)
        observe(11, isActive: true)
        try book.undo(undo)
        observe(30, isActive: false)
        #expect(history == ["Teams meeting 10-30"])
    }

    // MARK: Part of the interrupted Activity

    /// The latest meeting, assigned to the Activity it interrupted.
    func assignToInterrupted() throws {
        let meeting = try #require(book.timeEntries.last { $0.activity?.descriptionText == "Teams meeting" })
        try book.assign(meeting, to: #require(book.activities.first { $0.descriptionText == "Fix login" }))
    }

    @Test func aMeetingCanBePartOfTheInterruptedActivity() throws {
        try submit(0, "Fix login @Acme")
        call(10, 30)
        #expect(ended.interrupted == ["Fix login"])
        let undo = try #require(try book.recordingUndo { try assignToInterrupted() })
        #expect(history == ["Fix login @Acme 0-"])
        #expect(book.activities.count == 1)
        try book.undo(undo)
        #expect(history == ["Fix login @Acme 0-10", "Teams meeting 10-30", "Fix login @Acme 30-"])
    }

    @Test func itIsPartOfTheInterruptedActivityAlsoWhenAnotherRunsSince() throws {
        try submit(0, "Fix login @Acme")
        observe(10, isActive: true)
        observe(11, isActive: true)
        try submit(20, "Email")
        observe(30, isActive: false)
        #expect(ended.interrupted == ["Fix login"])
        try assignToInterrupted()
        #expect(history == ["Fix login @Acme 0-20", "Email 20-"])
    }

    @Test func meetingsBackToBackInterruptedTheSameActivity() throws {
        try submit(0, "Fix login @Acme")
        call(10, 20)
        call(20, 30)
        #expect(ended.interrupted == ["Fix login", "Fix login"])
        try assignToInterrupted()
        #expect(history == ["Fix login @Acme 0-10", "Teams meeting 10-20", "Fix login @Acme 20-"])
    }

    @Test func aMeetingThatInterruptedNothingIsPartOfNothing() {
        call(10, 30)
        #expect(ended.interrupted == [nil])
    }

    /// The question about the time since the call waits, too.
    @Test func assigningItKeepsTheAwayTimeAfterTheCall() throws {
        try submit(0, "Fix login @Acme")
        observe(10, isActive: true)
        observe(11, isActive: true)
        lock(20)
        observe(30, isActive: false)
        unlock(60)
        try assignToInterrupted()
        #expect(history == ["Fix login @Acme 0-30"])
        #expect(book.pendingAwayTime?.start == at(30))
        #expect(book.pendingAwayTime?.end == at(60))
        try book.resolveAwayTime(.discard, thenTracking: false)
        #expect(history == ["Fix login @Acme 0-30"])
    }

    // MARK: Start and end

    @Test func aMeetingInterruptsTheRunningActivity() throws {
        try submit(0, "Fix login @Acme")
        observe(30, isActive: true)
        observe(30.4, isActive: true)
        #expect(history == ["Fix login @Acme 0-"])
        observe(30.5, isActive: true)
        #expect(history == ["Fix login @Acme 0-30", "Teams meeting 30-"])
        observe(60, isActive: false)
        #expect(history == ["Fix login @Acme 0-30", "Teams meeting 30-60", "Fix login @Acme 60-"])
        #expect(ended.meetings == ["Teams meeting"])
    }

    @Test func withoutARunningActivityNothingRunsAfterwards() {
        call(30, 60)
        #expect(history == ["Teams meeting 30-60"])
        #expect(ended.meetings.count == 1)
    }

    @Test func aShortCallChangesNothing() throws {
        try submit(0, "Fix login")
        observe(30, isActive: true)
        observe(30.4, isActive: false)
        #expect(history == ["Fix login 0-"])
        #expect(ended.meetings.isEmpty)
    }

    @Test func meetingsBackToBackAreSeparate() throws {
        try submit(0, "Fix login")
        call(30, 45.2)
        // The Activity between them had no length.
        call(45.5, 60)
        #expect(history == ["Fix login 0-30", "Teams meeting 30-45", "Teams meeting 45-60", "Fix login 60-"])
        #expect(ended.meetings.count == 2)
    }

    @Test func aMeetingWithoutLengthLeavesTheActivityAlone() throws {
        try submit(0, "Fix login")
        call(30.1, 30.8)
        #expect(history == ["Fix login 0-"])
        #expect(ended.meetings.isEmpty)
    }

    @Test func anActivityStartedInTheSameMinuteContinues() throws {
        var discarded = 0
        book.onDiscard = { _ in discarded += 1 }
        try submit(30.1, "Fix login @Acme")
        call(30.3, 60)
        #expect(history == ["Teams meeting 30-60", "Fix login @Acme 60-"])
        #expect(discarded == 0)
    }

    @Test func aMeetingDoesNotOverlapWhatWasStoppedJustAfterItBegan() throws {
        try submit(0, "Fix login")
        observe(30.8, isActive: true)
        try submit(31, "stop")
        observe(31.4, isActive: true)
        observe(60, isActive: false)
        #expect(history == ["Fix login 0-31", "Teams meeting 31-60"])
    }

    // MARK: By hand

    @Test func startingByHandWins() throws {
        try submit(0, "Fix login")
        observe(30, isActive: true)
        observe(31, isActive: true)
        try submit(40, "Write report")
        observe(50, isActive: true)
        observe(60, isActive: false)
        #expect(history == ["Fix login 0-30", "Teams meeting 30-40", "Write report 40-"])
        #expect(ended.meetings.count == 1)
    }

    @Test func startingByHandBeforeTheMeetingCountsWins() throws {
        observe(30, isActive: true)
        try submit(30.2, "Meeting: Kickoff")
        observe(31, isActive: true)
        observe(60, isActive: false)
        #expect(history == ["Meeting: Kickoff 30-"])
    }

    @Test func stoppingByHandEndsTheMeeting() throws {
        try submit(0, "Fix login")
        observe(30, isActive: true)
        observe(31, isActive: true)
        try submit(40, "stop")
        observe(41, isActive: true)
        observe(60, isActive: false)
        #expect(history == ["Fix login 0-30", "Teams meeting 30-40"])
    }

    @Test func aDeletedMeetingStaysDeleted() throws {
        try submit(0, "Fix login")
        observe(30, isActive: true)
        observe(31, isActive: true)
        try book.delete(try #require(book.runningTimeEntry))
        observe(60, isActive: false)
        #expect(history == ["Fix login 0-30"])
        #expect(ended.meetings.isEmpty)
    }

    @Test func anActivityRenamedDuringTheMeetingContinuesUnderItsNewName() throws {
        try submit(0, "Fix login")
        observe(30, isActive: true)
        observe(31, isActive: true)
        try book.update(try #require(book.activities.first { $0.descriptionText == "Fix login" }), description: "Fix logout", project: nil)
        observe(60, isActive: false)
        #expect(history.last == "Fix logout 60-")
    }

    // MARK: Away Time

    @Test func missingInputDoesNotEndAMeeting() throws {
        try submit(0, "Fix login")
        observe(30, isActive: true)
        observe(31, isActive: true)
        input(55, last: 29)
        observe(60, isActive: false)
        input(69, last: 29)
        #expect(history.last == "Fix login 60-")
        // Ten minutes after the meeting.
        input(70, last: 29)
        #expect(history.last == "Fix login 60-60")
        input(80, last: 80)
        #expect(book.pendingAwayTime?.start == at(60))
        #expect(book.pendingAwayTime?.end == at(80))
    }

    @Test func aScreenLockDoesNotEndAMeeting() throws {
        try submit(0, "Fix login")
        observe(30, isActive: true)
        observe(31, isActive: true)
        lock(40)
        unlock(50)
        #expect(history.last == "Teams meeting 30-")
        #expect(book.pendingAwayTime == nil)
    }

    @Test func awayTimeStartsWhenTheCallEndsWithTheScreenLocked() throws {
        try submit(0, "Fix login")
        observe(30, isActive: true)
        observe(31, isActive: true)
        lock(40)
        observe(60, isActive: false)
        #expect(book.runningTimeEntry == nil)
        unlock(80)
        let away = try #require(book.pendingAwayTime)
        #expect(away.start == at(60) && away.end == at(80))
        #expect(away.lastActivity.descriptionText == "Fix login")
        try book.resolveAwayTime(.discard, thenTracking: true)
        #expect(history == ["Fix login 0-30", "Teams meeting 30-60", "Fix login 80-"])
    }

    @Test func aShortLockAfterTheCallIsNotAskedAbout() throws {
        try submit(0, "Fix login")
        observe(30, isActive: true)
        observe(31, isActive: true)
        lock(40)
        observe(60, isActive: false)
        unlock(62)
        #expect(book.pendingAwayTime == nil)
        #expect(history.last == "Fix login 60-")
    }

    @Test func sleepEndsAMeeting() throws {
        try submit(0, "Fix login")
        observe(30, isActive: true)
        observe(31, isActive: true)
        clock.now = at(60)
        book.systemWillSleep()
        clock.now = at(90)
        book.systemDidWake()
        #expect(history == ["Fix login 0-30", "Teams meeting 30-60", "Fix login 60-60"])
        #expect(book.pendingAwayTime?.start == at(60))
    }

    // MARK: A meeting while the question about Away Time waits

    /// "Fix login" from 0, away from 30 to 50, and a call from 55 that still goes on at 56.
    private func callWhileAsked() throws {
        try submit(0, "Fix login")
        lock(30)
        unlock(50)
        observe(55, isActive: true)
        observe(56, isActive: true)
        #expect(book.pendingAwayTime?.end == at(50))
        #expect(history == ["Fix login 0-30", "Teams meeting 55-"])
    }

    @Test func theAnswerDuringTheMeetingContinuesAfterIt() throws {
        try callWhileAsked()
        clock.now = at(57)
        try book.resolveAwayTime(.activity(description: "Lunch", project: nil), thenTracking: true)
        #expect(history == ["Fix login 0-30", "Lunch 30-55", "Teams meeting 55-"])
        observe(70, isActive: false)
        #expect(history.last == "Lunch 70-")
    }

    @Test func theAnswerAfterTheMeetingContinuesFromItsEnd() throws {
        try callWhileAsked()
        observe(70, isActive: false)
        // Leaving again does not move the question over the meeting.
        lock(75)
        unlock(85)
        #expect(book.pendingAwayTime?.end == at(50))
        try book.resolveAwayTime(.discard, thenTracking: true)
        #expect(history == ["Fix login 0-30", "Fix login 50-55", "Teams meeting 55-70", "Fix login 70-"])
    }

    @Test func stoppingAfterTheAnswerKeepsOnlyTheMeeting() throws {
        try callWhileAsked()
        try book.resolveAwayTime(.lastActivity, thenTracking: false)
        observe(70, isActive: false)
        #expect(history == ["Fix login 0-50", "Teams meeting 55-70"])
    }

    @Test func namingTheMeetingKeepsTheQuestion() throws {
        try callWhileAsked()
        observe(70, isActive: false)
        let meeting = try #require(book.timeEntries.last)
        try book.update(meeting, start: meeting.start, end: nil, description: "Meeting: Kickoff", project: nil)
        #expect(book.pendingAwayTime?.end == at(50))
    }

    /// Submitting what already runs discards the Away Time as well, and stores that (#185).
    @Test func restartingTheMeetingDiscardsTheAwayTime() throws {
        var discarded: [String] = []
        book.onDiscard = { discarded.append($0.activityDescription) }
        try submit(0, "Fix login @Acme")
        lock(0.5)
        unlock(30)
        #expect(book.pendingAwayTime != nil)
        observe(40, isActive: true)
        observe(41, isActive: true)
        try submit(45, "Teams meeting")
        #expect(book.pendingAwayTime == nil)
        #expect(!book.context.hasChanges)
        #expect(discarded == ["Fix login"])
        #expect(history == ["Teams meeting 40-"])
        try submit(50, "Teams meeting")
        #expect(discarded == ["Fix login"])
    }

    @Test func restartingTheMeetingKeepsTheQuestionWhenSavingFails() throws {
        try submit(0, "Fix login @Acme")
        lock(0.5)
        unlock(30)
        observe(40, isActive: true)
        observe(41, isActive: true)
        book.simulatedSaveFailure = DiskFull()
        #expect(throws: DiskFull.self) { try submit(45, "Teams meeting") }
        #expect(book.pendingAwayTime != nil)
        #expect(history == ["Fix login @Acme 0-0", "Teams meeting 40-"])
    }

    @Test func aCallIsAReturnFromInactivity() throws {
        try submit(0, "Fix login")
        input(40, last: 29)
        observe(50, isActive: true)
        observe(50.5, isActive: true)
        #expect(book.pendingAwayTime?.start == at(29))
        #expect(book.pendingAwayTime?.end == at(50))
        #expect(history == ["Fix login 0-29", "Teams meeting 50-"])
    }

    // MARK: Failed saves

    @Test func failedSavesAreTriedAgain() throws {
        try submit(0, "Fix login")
        observe(30, isActive: true)
        book.simulatedSaveFailure = DiskFull()
        observe(31, isActive: true)
        #expect(history == ["Fix login 0-"])
        book.simulatedSaveFailure = nil
        observe(32, isActive: true)
        #expect(history == ["Fix login 0-30", "Teams meeting 30-"])
        book.simulatedSaveFailure = DiskFull()
        observe(60, isActive: false)
        #expect(history.last == "Teams meeting 30-")
        #expect(ended.meetings.isEmpty)
        book.simulatedSaveFailure = nil
        observe(61, isActive: false)
        #expect(history == ["Fix login 0-30", "Teams meeting 30-60", "Fix login 60-"])
        #expect(ended.meetings.count == 1)
    }
}
