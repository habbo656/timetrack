import Foundation
import Testing
@testable import TimetrackCore // only to make saving fail

/// Planned Entries and taking them over (ticket #1). Tracked on Monday: "Checkout API" @Acme 10:00–12:00, "Phone call"
/// 12:00–12:10, "Standup" 12:10–12:30, "Checkout API" @Acme running since 14:00; it is 15:00.
@MainActor
struct PlannedEntryTests {
    struct DiskFull: Error {}
    let clock = TestClock(now: ReportTests.monday)
    let book: ProjectBook
    let acme: Project
    let calendar = TrackingTests.utc
    let tracked = ["10:00–12:00 Checkout API @Acme", "12:00–12:10 Phone call", "12:10–12:30 Standup", "14:00– Checkout API @Acme"]

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        for (time, text) in [(at(10), "Checkout API @Acme"), (at(12), "Phone call"), (at(12, 10), "Standup"), (at(12, 30), "stop"),
                             (at(14), "Checkout API @Acme")] {
            clock.now = time
            try book.submitInputLine(text)
        }
        clock.now = at(15)
    }

    func at(_ hour: Int, _ minute: Int = 0) -> Date { ReportTests.monday.addingTimeInterval(Double(hour * 3600 + minute * 60)) }

    var history: [String] {
        func time(_ date: Date) -> String {
            let minutes = Int(date.timeIntervalSince(ReportTests.monday) / 60)
            return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
        }
        return book.timeEntries.map { "\(time($0.start))–\($0.end.map(time) ?? "") \($0.activity.map(book.inputText) ?? "?")" }
    }
    var plans: [PlannedEntryValue] { book.plannedEntries(from: at(0), to: at(72)) }

    @discardableResult
    func plan(_ start: Date, _ end: Date, _ description: String = "Meeting", project: Project? = nil) throws -> PlannedEntryValue {
        try book.createPlannedEntry(description, project: project, start: start, end: end, calendar: calendar)
    }

    /// Takes a plan over, checks that one undo restores everything, and leaves it taken over.
    func takeOver(_ start: Date, _ end: Date, _ description: String = "Meeting", project: Project? = nil) throws {
        let plan = try plan(start, end, description), before = history, booking = book.bookedUntil
        let undo = try #require(try book.recordingUndo { try book.takeOverPlannedEntry(plan.id, project: project) })
        let after = history
        #expect(plans.isEmpty)
        try book.undo(undo)
        #expect(history == before)
        #expect(plans == [plan])
        #expect(book.bookedUntil == booking)
        try book.takeOverPlannedEntry(plan.id, project: project)
        #expect(history == after)
    }

    // MARK: Storing

    @Test func aPlanIsNoTrackedTime() throws {
        let report = { [book, calendar] in
            book.report(days: [ReportTests.monday], calendar: calendar, roundingGridMinutes: 15, runningUntil: ReportTests.monday.addingTimeInterval(15 * 3600))[0].trackedMinutes
        }
        let minutes = report(), balance = book.overtimeBalanceMinutes(calendar: calendar, roundingGridMinutes: 15, asOf: at(15))
        let gaps = book.gapFills(days: [at(0)], calendar: calendar).count
        let export = try book.markdownExport(days: [at(0)], period: .day, calendar: calendar, roundingGridMinutes: 15, runningUntil: at(15))
        let revision = book.historyRevision
        try plan(at(12, 30), at(12, 35), "Between")
        try plan(at(13), at(17), project: acme)
        #expect(history == tracked)
        #expect(report() == minutes)
        #expect(book.overtimeBalanceMinutes(calendar: calendar, roundingGridMinutes: 15, asOf: at(15)) == balance)
        #expect(book.gapFills(days: [at(0)], calendar: calendar).count == gaps)
        #expect(try book.markdownExport(days: [at(0)], period: .day, calendar: calendar, roundingGridMinutes: 15, runningUntil: at(15)) == export)
        #expect(book.activities.count == 3)
        #expect(book.historyRevision == revision)
    }

    @Test func plansAreFoundByPeriodAndMayOverlap() throws {
        try plan(at(16), at(17), "Short")
        try plan(at(16), at(18), "Long")
        try plan(at(23), at(25), "Night")
        #expect(plans.map(\.description) == ["Long", "Short", "Night"])
        #expect(book.plannedEntries(from: at(24), to: at(48)).map(\.description) == ["Night"])
        #expect(book.plannedEntries(from: at(17), to: at(18)).map(\.description) == ["Long"])
    }

    @Test func aPlanCanBeChangedDeletedAndUndone() throws {
        let plan = try plan(at(16), at(17))
        let undoUpdate = try #require(try book.recordingUndo {
            try book.updatePlannedEntry(plan.id, description: "Demo", project: acme, start: at(17), end: at(18), calendar: calendar)
        })
        #expect(plans.map(\.description) == ["Demo"])
        #expect(plans.first?.projectID == acme.id)
        let undoMove = try #require(try book.recordingUndo {
            try book.changeTimes(ofPlannedEntry: plan.id, start: at(19), end: at(20), calendar: calendar)
        })
        let undoDelete = try #require(try book.recordingUndo { try book.deletePlannedEntry(plan.id) })
        #expect(plans.isEmpty)
        try book.undo(undoDelete)
        #expect(plans.first?.start == at(19))
        try book.undo(undoMove)
        #expect(plans.first?.start == at(17))
        try book.undo(undoUpdate)
        #expect(plans == [plan])
    }

    @Test func impossibleTimesAreRefused() throws {
        #expect(throws: TimeEntryEditError.endNotAfterStart) { try plan(at(16), at(16)) }
        #expect(throws: TimeEntryEditError.tooLong) { try plan(at(16), at(41)) }
        #expect(throws: TimeEntryEditError.tooEarly(earliest: calendar.earliestSelectableDay)) {
            try plan(calendar.earliestSelectableDay.addingTimeInterval(-60), calendar.earliestSelectableDay)
        }
        #expect(plans.isEmpty)
    }

    @Test func aDeletedProjectsPlansStayWithoutIt() throws {
        let website = try book.createProject(name: "Website", description: nil, colorHex: "#F59E0B")
        let plan = try plan(at(16), at(17), project: website)
        let undo = try #require(try book.recordingUndo { try book.deletePlannedEntry(plan.id) })
        try book.undo(undo)
        try book.delete(website)
        #expect(plans.map(\.projectID) == [nil])
    }

    // MARK: Taking over the past

    @Test func intoFreeTimeNothingElseChanges() throws {
        #expect(try book.takeOverChanges(plan(at(13), at(13, 30), "Other")).isEmpty)
        try book.deletePlannedEntry(plans[0].id)
        try takeOver(at(13), at(13, 30), project: acme)
        #expect(history == tracked[..<3] + ["13:00–13:30 Meeting @Acme"] + tracked[3...])
        #expect(book.bookedUntil == nil)
    }

    @Test func aTimeEntryAroundItIsSplit() throws {
        let plan = try plan(at(11), at(11, 30))
        let changes = book.takeOverChanges(plan)
        #expect(changes.map(\.activityDescription) == ["Checkout API"])
        #expect(changes[0].rest == [.init(start: at(10), end: at(11)), .init(start: at(11, 30), end: at(12))])
        try book.deletePlannedEntry(plan.id)
        try takeOver(at(11), at(11, 30))
        #expect(history == ["10:00–11:00 Checkout API @Acme", "11:00–11:30 Meeting", "11:30–12:00 Checkout API @Acme"] + tracked[1...])
    }

    @Test func severalAreShortenedAndRemoved() throws {
        let plan = try plan(at(11, 45), at(12, 20))
        #expect(book.takeOverChanges(plan).map(\.rest) == [[.init(start: at(10), end: at(11, 45))], [], [.init(start: at(12, 20), end: at(12, 30))]])
        try book.deletePlannedEntry(plan.id)
        try takeOver(at(11, 45), at(12, 20))
        #expect(history == ["10:00–11:45 Checkout API @Acme", "11:45–12:20 Meeting", "12:20–12:30 Standup", tracked[3]])
        // It had no other Time Entries.
        #expect(!book.activities.contains { $0.descriptionText == "Phone call" })
    }

    @Test func oneThatOnlyTouchesOthersChangesNothing() throws {
        try takeOver(at(12, 30), at(14))
        #expect(history == tracked[..<3] + ["12:30–14:00 Meeting"] + tracked[3...])
    }

    @Test func theRunningOneIsCutAndKeepsRunning() throws {
        try book.book(until: at(18))
        try takeOver(at(14, 15), at(14, 45))
        #expect(history == tracked[..<3] + ["14:00–14:15 Checkout API @Acme", "14:15–14:45 Meeting", "14:45– Checkout API @Acme"])
        #expect(book.bookedUntil == at(18))
    }

    @Test func theRunningOneStartsLaterWhenItBeganDuringIt() throws {
        try takeOver(at(13, 30), at(14, 30))
        #expect(history == tracked[..<3] + ["13:30–14:30 Meeting", "14:30– Checkout API @Acme"])
    }

    @Test func aPlanEndingNowIsPast() throws {
        try takeOver(at(14, 30), at(15))
        #expect(history == tracked[..<3] + ["14:00–14:30 Checkout API @Acme", "14:30–15:00 Meeting", "15:00– Checkout API @Acme"])
    }

    @Test func theActivityOfARemovedTimeEntryIsUsedAgain() throws {
        try takeOver(at(12), at(12, 10), "Phone call")
        #expect(history == tracked)
        #expect(book.activities.filter { $0.descriptionText == "Phone call" }.count == 1)
    }

    // MARK: Taking over an ongoing one

    @Test func anOngoingOneRunsFromItsStartBookedUntilItsEnd() throws {
        try takeOver(at(14, 30), at(16), project: acme)
        #expect(history == tracked[..<3] + ["14:00–14:30 Checkout API @Acme", "14:30– Meeting @Acme"])
        #expect(book.bookedUntil == at(16))
    }

    @Test func itReplacesAnEarlierBooking() throws {
        try book.book(until: at(18))
        try takeOver(at(14, 30), at(16))
        #expect(book.bookedUntil == at(16))
    }

    @Test func itRemovesARunningOneThatBeganDuringItAndCutsEarlierOnes() throws {
        try takeOver(at(12, 20), at(16))
        #expect(history == tracked[..<2] + ["12:10–12:20 Standup", "12:20– Meeting"])
    }

    @Test func atItsVeryStartItEndsTheRunningOne() throws {
        #expect(try book.takeOverChanges(plan(at(15), at(16), "Other")).map(\.rest) == [[.init(start: at(14), end: at(15))]])
        try book.deletePlannedEntry(plans[0].id)
        try takeOver(at(15), at(16))
        #expect(history == tracked[..<3] + ["14:00–15:00 Checkout API @Acme", "15:00– Meeting"])
    }

    @Test func withNothingRunningItStarts() throws {
        try book.stopTracking()
        clock.now = at(15, 30)
        try takeOver(at(15, 15), at(16))
        #expect(history.last == "15:15– Meeting")
        #expect(book.bookedUntil == at(16))
    }

    @Test func itReplacesTheMeetingBeingTracked() throws {
        for minute in [2, 3] {
            clock.now = at(15, minute)
            book.callObserved(isActive: true, placeholder: "Teams meeting")
        }
        var asked = 0
        book.onMeetingEnded = { _, _ in asked += 1 }
        try takeOver(at(15), at(16), "Customer demo")
        clock.now = at(15, 40)
        book.callObserved(isActive: false, placeholder: "Teams meeting")
        #expect(history == tracked[..<3] + ["14:00–15:00 Checkout API @Acme", "15:00– Customer demo"])
        #expect(asked == 0)
    }

    /// Lets a call begin at `minute` past three and last long enough to be tracked.
    private func meet(at minute: Int) {
        for minute in [minute, minute + 1] {
            clock.now = at(15, minute)
            book.callObserved(isActive: true, placeholder: "Teams meeting")
        }
    }

    private func hangUp(at minute: Int) {
        clock.now = at(15, minute)
        book.callObserved(isActive: false, placeholder: "Teams meeting")
    }

    @Test func undoneDuringACallTheMeetingIsTrackedOn() throws {
        meet(at: 2)
        let plan = try plan(at(15), at(16))
        let undo = try #require(try book.recordingUndo { try book.takeOverPlannedEntry(plan.id, project: nil) })
        clock.now = at(15, 5)
        try book.undo(undo)
        hangUp(at: 20)
        #expect(history == tracked[..<3] + ["14:00–15:02 Checkout API @Acme", "15:02–15:20 Teams meeting", "15:20– Checkout API @Acme"])
    }

    @Test func undoneDuringACallThatBeganLaterTheEarlierActivityContinues() throws {
        let plan = try plan(at(14, 30), at(16))
        let undo = try #require(try book.recordingUndo { try book.takeOverPlannedEntry(plan.id, project: nil) })
        meet(at: 10)
        clock.now = at(15, 15)
        try book.undo(undo)
        hangUp(at: 20)
        #expect(history == tracked[..<3] + ["14:00–15:10 Checkout API @Acme", "15:10–15:20 Teams meeting", "15:20– Checkout API @Acme"])
        #expect(book.bookedUntil == nil)
    }

    @Test func undoneLaterTheFormerActivityHasRunOn() throws {
        let plan = try plan(at(14, 30), at(16))
        let undo = try #require(try book.recordingUndo { try book.takeOverPlannedEntry(plan.id, project: nil) })
        clock.now = at(15, 30)
        try book.stopTracking()
        try book.undo(undo)
        #expect(history == tracked[..<3] + ["14:00–15:30 Checkout API @Acme"])
        #expect(plans == [plan])
    }

    @Test func undoKeepsABookingChangedSince() throws {
        let plan = try plan(at(14, 30), at(16))
        let undo = try #require(try book.recordingUndo { try book.takeOverPlannedEntry(plan.id, project: nil) })
        try book.book(until: at(17))
        try book.undo(undo)
        #expect(history == tracked)
        #expect(book.bookedUntil == at(17))
    }

    // MARK: Refusals

    @Test func aPlanInTheFutureCannotBeTakenOver() throws {
        let plan = try plan(at(15, 1), at(16))
        #expect(!book.canTakeOver(plan))
        #expect(throws: TimeEntryEditError.inFuture) { try book.takeOverPlannedEntry(plan.id, project: nil) }
        #expect(history == tracked)
        clock.now = at(15, 1)
        #expect(book.canTakeOver(plan))
    }

    @Test func aFailedSaveChangesNothing() throws {
        let plan = try plan(at(14, 30), at(16))
        try book.book(until: at(18))
        book.simulatedSaveFailure = DiskFull()
        #expect(throws: DiskFull.self) { try book.takeOverPlannedEntry(plan.id, project: nil) }
        book.simulatedSaveFailure = nil
        #expect(history == tracked)
        #expect(plans == [plan])
        #expect(book.bookedUntil == at(18))
    }

    // MARK: Dragging

    @Test func newPlansEndInTheFuture() {
        func new(_ from: Date, _ to: Date) -> [Date]? { book.newPlannedInterval(from: from, to: to, calendar: calendar).map { [$0.start, $0.end] } }
        #expect(new(at(16, 4), at(17, 10)) == [at(16), at(17, 15)])
        #expect(new(at(17), at(16)) == [at(16), at(17)])
        #expect(new(at(16), at(16, 2)) == [at(16), at(16, 15)])
        // From tracked time into the future.
        #expect(new(at(11), at(16)) == [at(11), at(16)])
        #expect(new(at(13), at(14)) == nil)
        #expect(new(at(13), at(15)) == nil)
        // The pointer decides, not the quarter hour it is nearest to.
        clock.now = at(15, 14)
        #expect(new(at(13), at(15, 10)) == nil)
        clock.now = at(15, 2)
        #expect(new(at(13), at(15, 5)) == [at(13), at(15, 15)])
        clock.now = at(15)
        // Not beyond the Day.
        #expect(new(at(23, 58), at(24)) == [at(23, 45), at(24)])
        #expect(book.defaultPlannedInterval(at: at(16, 20)) == DateInterval(start: at(16, 15), end: at(16, 45)))
        #expect(book.defaultPlannedInterval(at: at(13)) == nil)
    }

    @Test func plansMoveAndResizeAnywhere() throws {
        let short = try plan(at(16, 10), at(16, 40))
        func moved(_ start: Date, _ day: Date) -> Date { book.moved(short, toStart: start, on: day, calendar: calendar).start }
        #expect(moved(at(11, 4), at(0)) == at(11))
        #expect(moved(at(16, 9), at(0)) == at(16, 10))
        #expect(moved(at(40, 20), at(24)) == at(40, 15))
        #expect(moved(at(24), at(0)) == at(23, 30))
        #expect(book.resized(short, .end, to: at(18, 2), calendar: calendar) == DateInterval(start: at(16, 10), end: at(18)))
        #expect(book.resized(short, .end, to: at(12), calendar: calendar).end == at(16, 25))
        #expect(book.resized(short, .start, to: at(20), calendar: calendar).start == at(16, 25))
        #expect(book.resized(short, .end, to: at(60), calendar: calendar).duration == 24 * 3600)
        #expect(book.canMove(short, calendar: calendar))
        #expect(try !book.canMove(plan(at(23), at(25)), calendar: calendar))
    }

    // MARK: Layout

    @Test func withoutOverlapBothLayersKeepTheFullWidth() {
        let places = TimelineColumn.layered(tracked: [8...9, 9...10], planned: [10...11])
        #expect(places.tracked == [0...1, 0...1])
        #expect(places.planned == [0...1])
    }

    @Test func aPlanStaysVisibleBesideTrackedTime() {
        let places = TimelineColumn.layered(tracked: [8...10, 12...13], planned: [9...9.5])
        #expect(places.tracked == [0...0.7, 0...1])
        #expect(places.planned == [0...1])
    }

    /// Whatever overlaps: tracked blocks never cover each other, and each plan has a place of its own beside them.
    @Test func everyBlockHasAVisiblePlace() {
        let tracked: [ClosedRange<Double>] = [8...10.5, 10...10.4, 10.3...11, 11...12.5, 14...15]
        let planned: [ClosedRange<Double>] = [9...9.5, 10.2...11.2, 10.4...10.8, 10.5...12, 14.5...16, 14.6...15]
        let places = TimelineColumn.layered(tracked: tracked, planned: planned)
        func overlap(_ a: ClosedRange<Double>, _ b: ClosedRange<Double>) -> Bool {
            a.lowerBound < b.upperBound - 1e-9 && b.lowerBound < a.upperBound - 1e-9
        }
        for (i, j) in tracked.indices.flatMap({ i in tracked.indices.filter { $0 > i }.map { (i, $0) } }) where overlap(tracked[i], tracked[j]) {
            #expect(!overlap(places.tracked[i], places.tracked[j]))
        }
        for (i, j) in planned.indices.flatMap({ i in planned.indices.filter { $0 > i }.map { (i, $0) } }) where overlap(planned[i], planned[j]) {
            #expect(!overlap(places.planned[i], places.planned[j]))
        }
        for (plan, extent) in planned.enumerated() {
            let covered = tracked.indices.filter { overlap(tracked[$0], extent) }.map { places.tracked[$0].upperBound }.max() ?? 0
            #expect(places.planned[plan].upperBound - covered > 0.1)
        }
    }
}
