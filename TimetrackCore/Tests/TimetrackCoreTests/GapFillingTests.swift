import Foundation
import Testing
import TimetrackCore

/// Filling the gaps between Time Entries (ticket #49).
@MainActor
struct GapFillingTests {
    let clock = TestClock(now: ReportTests.monday)
    let book: ProjectBook
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .gmt
        return calendar
    }()

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        clock.now = at(24 * 7)
        try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
    }

    func at(_ hour: Int, _ minute: Int = 0) -> Date {
        ReportTests.monday.addingTimeInterval(Double(hour * 3600 + minute * 60))
    }

    func track(_ description: String, _ start: Date, _ end: Date, project: Project? = nil) throws {
        try book.createTimeEntry(description, project: project, start: start, end: end)
    }

    func time(_ date: Date) -> String {
        let minutes = Int(date.timeIntervalSince(ReportTests.monday) / 60)
        return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
    }

    /// Every Time Entry as "9:00–10:00 Fix login"; hours count from Monday's midnight.
    var history: [String] {
        book.timeEntries.map { "\(time($0.start))–\($0.end.map(time) ?? "") \($0.activity?.descriptionText ?? "?")" }
    }

    @Test func aGapIsSplitInTheMiddle() throws {
        try track("Fix login", at(9), at(10))
        try track("Read mail", at(10, 10), at(11))
        _ = try book.fillGaps(days: [at(0)], calendar: calendar)
        #expect(history == ["9:00–10:05 Fix login", "10:05–11:00 Read mail"])
    }

    @Test func theEarlierTimeEntryGetsTheExtraMinuteOfAnOddGap() throws {
        try track("Fix login", at(9), at(10))
        try track("Read mail", at(10, 5), at(11))
        try track("Call", at(11, 1), at(12))
        _ = try book.fillGaps(days: [at(0)], calendar: calendar)
        #expect(history == ["9:00–10:03 Fix login", "10:03–11:01 Read mail", "11:01–12:00 Call"])
    }

    @Test func gapsOfTheLimitOrMoreStay() throws {
        try track("Fix login", at(9), at(10))
        try track("Read mail", at(10, 15), at(11))
        try track("Call", at(11, 14), at(12))
        _ = try book.fillGaps(days: [at(0)], calendar: calendar)
        #expect(history == ["9:00–10:00 Fix login", "10:15–11:07 Read mail", "11:07–12:00 Call"])
    }

    @Test func theLimitCanBeChanged() throws {
        try track("Fix login", at(9), at(10))
        try track("Read mail", at(10, 20), at(11))
        try book.setGapLimitMinutes(21)
        _ = try book.fillGaps(days: [at(0)], calendar: calendar)
        #expect(history == ["9:00–10:10 Fix login", "10:10–11:00 Read mail"])
    }

    @Test func onlyGapsWithinTheGivenDaysAreFilled() throws {
        try track("Monday", at(9), at(10))
        try track("Monday late", at(10, 10), at(23, 55))
        // A gap across midnight belongs to no Day.
        try track("Tuesday", at(24, 5), at(33))
        try track("Tuesday late", at(33, 10), at(34))
        try track("Wednesday", at(57), at(58))
        try track("Wednesday late", at(58, 10), at(59))
        _ = try book.fillGaps(days: [at(0), at(48)], calendar: calendar)
        #expect(history == ["9:00–10:05 Monday", "10:05–23:55 Monday late", "24:05–33:00 Tuesday", "33:10–34:00 Tuesday late",
                            "57:00–58:05 Wednesday", "58:05–59:00 Wednesday late"])
    }

    // MARK: Merging

    @Test func timeEntriesOfTheSameActivityBecomeOne() throws {
        try track("Fix login", at(9), at(10))
        try track("Fix login", at(10, 5), at(11))
        // Touching without a gap.
        try track("Fix login", at(11), at(12))
        try track("Read mail", at(12, 10), at(13))
        _ = try book.fillGaps(days: [at(0)], calendar: calendar)
        #expect(history == ["9:00–12:05 Fix login", "12:05–13:00 Read mail"])
    }

    @Test func theSameDescriptionInAnotherProjectIsNotMerged() throws {
        try track("Fix login", at(9), at(10))
        try track("Fix login", at(10), at(11), project: book.projects[0])
        _ = try book.fillGaps(days: [at(0)], calendar: calendar)
        #expect(history == ["9:00–10:00 Fix login", "10:00–11:00 Fix login"])
    }

    @Test func aLongGapKeepsTheSameActivityApart() throws {
        try track("Fix login", at(9), at(10))
        try track("Fix login", at(10, 15), at(11))
        _ = try book.fillGaps(days: [at(0)], calendar: calendar)
        #expect(history == ["9:00–10:00 Fix login", "10:15–11:00 Fix login"])
    }

    @Test func theRunningTimeEntryKeepsRunning() throws {
        try track("Fix login", at(9), at(10))
        clock.now = at(10, 4)
        try book.start("Fix login", project: nil)
        clock.now = at(11)
        _ = try book.fillGaps(days: [at(0)], calendar: calendar)
        #expect(history == ["9:00– Fix login"])
    }

    // MARK: Preview

    @Test func thePreviewListsEachChangeAndChangesNothing() throws {
        try track("Fix login", at(9), at(10), project: book.projects[0])
        try track("Read mail", at(10, 10), at(11))
        try track("Read mail", at(11), at(12))
        try track("Call", at(13), at(14))
        let before = history
        let fills = book.gapFills(days: [at(0)], calendar: calendar)
        #expect(history == before)
        #expect(fills.map(\.earlierActivity) == ["Fix login @Acme", "Read mail"])
        #expect(fills.map(\.laterActivity) == ["Read mail", "Read mail"])
        #expect(fills.map(\.start) == [at(10), at(11)])
        #expect(fills.map(\.end) == [at(10, 10), at(11)])
        #expect(fills.map(\.moment) == [at(10, 5), at(11)])
        #expect(fills.map(\.merges) == [false, true])
        #expect(fills.map(\.minutes) == [10, 0])
    }

    // MARK: Undo

    @Test func undoRestoresEveryTimeEntry() throws {
        try track("Fix login", at(9), at(10))
        try track("Fix login", at(10, 5), at(11))
        try track("Read mail", at(11, 10), at(12))
        try track("Read mail", at(12), at(13))
        let before = history, ids = book.timeEntries.map(\.id)
        let undo = try book.fillGaps(days: [at(0)], calendar: calendar)
        #expect(history == ["9:00–11:05 Fix login", "11:05–13:00 Read mail"])
        try book.undo(undo)
        #expect(history == before)
        #expect(book.timeEntries.map(\.id) == ids)
        #expect(book.activities.count == 2)
    }

    @Test(arguments: [false, true]) func undoKeepsWhatWasTrackedSince(merged: Bool) throws {
        try track("Fix login", at(9), at(10))
        clock.now = at(10, 10)
        let running = merged ? "Fix login" : "Read mail"
        try book.start(running, project: nil)
        clock.now = at(11)
        let undo = try book.fillGaps(days: [at(0)], calendar: calendar)
        clock.now = at(12)
        try book.start("Call", project: nil)
        try book.undo(undo)
        #expect(history == ["9:00–10:00 Fix login", "10:10–12:00 \(running)", "12:00– Call"])
    }

    /// Without filling the gap, stopping within the minute it started would have discarded it.
    @Test(arguments: [false, true]) func undoLeavesNoTimeEntryWithoutLength(merged: Bool) throws {
        try track("Fix login", at(9), at(10))
        clock.now = at(10, 10)
        try book.start(merged ? "Fix login" : "Read mail", project: nil)
        let undo = try book.fillGaps(days: [at(0)], calendar: calendar)
        try book.stopTracking()
        try book.undo(undo)
        #expect(history == ["9:00–10:00 Fix login"])
        #expect(book.activities.map(\.descriptionText) == ["Fix login"])
    }

    @Test func undoIsRefusedOnceTheTimeEntriesChanged() throws {
        try track("Fix login", at(9), at(10))
        try track("Read mail", at(10, 10), at(11))
        let undo = try book.fillGaps(days: [at(0)], calendar: calendar)
        try book.update(book.timeEntries[1], start: at(10, 30), end: at(11), description: "Read mail", project: nil)
        let changed = history
        #expect(throws: GapFillUndoError.changedSince) { try book.undo(undo) }
        #expect(history == changed)
        try book.delete(book.timeEntries[1])
        #expect(throws: GapFillUndoError.changedSince) { try book.undo(undo) }
        #expect(history == ["9:00–10:05 Fix login"])
    }

    @Test func aProjectSummaryIsOutdatedUntilUndo() throws {
        try track("Fix login", at(9), at(10))
        try track("Read mail", at(10, 10), at(11))
        try book.setProjectSummary("Did things", day: at(0), project: nil, calendar: calendar)
        func isOutdated() -> Bool? {
            book.report(days: [at(0)], calendar: calendar, roundingGridMinutes: 1, runningUntil: at(24))[0].projects[0].summary?.isOutdated
        }
        let undo = try book.fillGaps(days: [at(0)], calendar: calendar)
        #expect(isOutdated() == true)
        try book.undo(undo)
        #expect(isOutdated() == false)
    }
}
