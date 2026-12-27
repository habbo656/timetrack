import Foundation
import Testing
import TimetrackCore

/// Correcting Time Entries in the Report (spec #5, stories 52–61 and 64; ticket #24). The history: "Fix login" @Acme
/// 9:00–10:00, "Read mail" 10:00–10:30, a gap, "Fix login" @Acme running since 11:00; it is 12:00.
@MainActor
struct TimeEntryEditingTests {
    let clock = TestClock(now: ReportTests.monday)
    let book: ProjectBook
    let acme: Project

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        for (time, text) in [(at(9), "Fix login @Acme"), (at(10), "Read mail"), (at(10, 30), "stop"), (at(11), "Fix login @Acme")] {
            clock.now = time
            try book.submitInputLine(text)
        }
        clock.now = at(12)
    }

    func at(_ hour: Int, _ minute: Int = 0, second: Int = 0) -> Date {
        ReportTests.monday.addingTimeInterval(Double(hour * 3600 + minute * 60 + second))
    }

    func entry(at start: Date) throws -> TimeEntry {
        try #require(book.timeEntries.first { $0.start == start })
    }

    /// Every Time Entry as "9:00–10:00 Fix login".
    var history: [String] {
        func time(_ date: Date) -> String {
            let minutes = Int(date.timeIntervalSince(ReportTests.monday) / 60)
            return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
        }
        return book.timeEntries.map { "\(time($0.start))–\($0.end.map(time) ?? "") \($0.activity?.descriptionText ?? "?")" }
    }

    static let unchanged = ["9:00–10:00 Fix login", "10:00–10:30 Read mail", "11:00– Fix login"]

    // MARK: Start and end

    @Test func startAndEndCanBeChanged() throws {
        let mail = try entry(at: at(10))
        try book.update(mail, start: at(10, 15), end: at(10, 45), description: "Read mail", project: nil)
        #expect(history == ["9:00–10:00 Fix login", "10:15–10:45 Read mail", "11:00– Fix login"])
        #expect(try entry(at: at(10, 15)).id == mail.id)
    }

    @Test func timesAreCutToTheMinute() throws {
        try book.update(try entry(at: at(10)), start: at(10, 5, second: 40), end: at(10, 20, second: 59), description: "Read mail", project: nil)
        #expect(history[1] == "10:05–10:20 Read mail")
    }

    @Test func anOverlapIsRefusedNamingTheConflictingTimeEntry() throws {
        let mail = try entry(at: at(10)), login = try entry(at: at(9)), running = try entry(at: at(11))
        #expect(throws: TimeEntryEditError.overlaps(ConflictingTimeEntry(
            id: login.id, activityDescription: "Fix login", start: at(9), end: at(10)))) {
            try book.update(mail, start: at(9, 59), end: at(10, 30), description: "Read mail", project: nil)
        }
        #expect(throws: TimeEntryEditError.overlaps(ConflictingTimeEntry(
            id: running.id, activityDescription: "Fix login", start: at(11), end: nil))) {
            try book.update(mail, start: at(10), end: at(11, 1), description: "Read mail", project: nil)
        }
        #expect(history == Self.unchanged)
    }

    @Test func aRefusedEditDoesNotReassignEither() throws {
        #expect(throws: TimeEntryEditError.self) {
            try book.update(try entry(at: at(10)), start: at(9), end: at(10, 30), description: "Call", project: acme)
        }
        #expect(history == Self.unchanged)
        #expect(!book.activities.contains { $0.descriptionText == "Call" })
    }

    @Test func theEndMustBeAfterTheStartAndNotInTheFuture() throws {
        let mail = try entry(at: at(10))
        for end in [at(9, 50), at(10), at(10, 0, second: 59)] {
            #expect(throws: TimeEntryEditError.endNotAfterStart) {
                try book.update(mail, start: at(10), end: end, description: "Read mail", project: nil)
            }
        }
        #expect(throws: TimeEntryEditError.inFuture) {
            try book.update(mail, start: at(10, 30), end: at(12, 1), description: "Read mail", project: nil)
        }
        #expect(history == Self.unchanged)
    }

    // MARK: Plausible dates (ticket #101)

    let calendar = TrackingTests.utc

    /// Stores a Time Entry that no edit by hand could create, by tracking it.
    func track(_ text: String, from start: Date, to end: Date) throws -> TimeEntry {
        let now = clock.now
        defer { clock.now = now }
        clock.now = start
        try book.submitInputLine(text)
        clock.now = end
        try book.stopTracking()
        return try entry(at: start)
    }

    @Test func aStartBeforeTheEarliestSelectableDayIsRefused() throws {
        let earliest = calendar.earliestSelectableDay, login = try entry(at: at(9))
        let refusal = TimeEntryEditError.tooEarly(earliest: earliest)
        let year26 = try #require(calendar.date(from: DateComponents(year: 26, month: 12, day: 14, hour: 9)))
        for start in [earliest.addingTimeInterval(-60), year26] {
            #expect(throws: refusal) {
                try book.createTimeEntry("Call", project: nil, start: start, end: earliest.addingTimeInterval(3600), calendar: calendar)
            }
            #expect(throws: refusal) { try book.changeTimes(of: login, start: start, end: at(10), calendar: calendar) }
            #expect(throws: refusal) {
                try book.update(login, start: start, end: at(10), description: "Call", project: nil, calendar: calendar)
            }
        }
        #expect(history == Self.unchanged)
        let first = try book.createTimeEntry("Call", project: nil, start: earliest, end: earliest.addingTimeInterval(3600), calendar: calendar)
        #expect(first.start == earliest)
    }

    @Test func aTimeEntryLastsAtMost24Hours() throws {
        #expect(throws: TimeEntryEditError.tooLong) {
            try book.createTimeEntry("Call", project: nil, start: at(-24, -1), end: at(0))
        }
        let day = try book.createTimeEntry("Call", project: nil, start: at(-24), end: at(0))
        #expect(throws: TimeEntryEditError.tooLong) { try book.changeTimes(of: day, start: at(-24), end: at(0, 1)) }
        #expect(throws: TimeEntryEditError.tooLong) { try book.changeTimes(of: day, start: at(-24, -1), end: at(0)) }
        #expect(day.start == at(-24) && day.end == at(0))
    }

    @Test func theRunningTimeEntryStartsAtMost24HoursAgo() throws {
        for start in [at(9), at(10)] { try book.delete(try entry(at: start)) }
        let running = try #require(book.runningTimeEntry)
        #expect(throws: TimeEntryEditError.tooLong) { try book.changeTimes(of: running, start: at(-12, -1), end: nil) }
        try book.changeTimes(of: running, start: at(-12), end: nil)
        // Left running, it gets longer; its start can only come closer.
        clock.now = at(20)
        #expect(throws: TimeEntryEditError.tooLong) { try book.changeTimes(of: running, start: at(-12, -1), end: nil) }
        try book.changeTimes(of: running, start: at(-10), end: nil)
        try book.stopTracking()
        #expect(running.start == at(-10) && running.end == at(20))
    }

    @Test func aTimeEntryThatIsTooLongAlreadyCanBeCorrected() throws {
        try book.delete(try #require(book.runningTimeEntry))
        let long = try track("Forgotten", from: at(-80), to: at(-30))
        try book.update(long, start: at(-80), end: at(-30), description: "Call", project: nil)
        #expect(long.activity?.descriptionText == "Call")
        try book.changeTimes(of: long, start: at(-80), end: at(-40))
        #expect(throws: TimeEntryEditError.tooLong) { try book.changeTimes(of: long, start: at(-80), end: at(-39)) }
        #expect(throws: TimeEntryEditError.tooLong) { try book.changeTimes(of: long, start: at(-81), end: at(-40)) }
        #expect(long.start == at(-80) && long.end == at(-40))
        // Splitting and merging again joins only what was there.
        let second = try book.split(long, at: at(-60))
        try book.merge(long, with: second)
        #expect(long.end == at(-40))
        try book.delete(long)
        #expect(history == ["9:00–10:00 Fix login", "10:00–10:30 Read mail"])
    }

    @Test func aTimeEntryStoredTooEarlyCanBeCorrected() throws {
        try book.delete(try #require(book.runningTimeEntry))
        let start = calendar.earliestSelectableDay.addingTimeInterval(-7200), end = start.addingTimeInterval(3600)
        let early = try track("Clock was wrong", from: start, to: end)
        try book.update(early, start: start, end: end, description: "Call", project: nil, calendar: calendar)
        try book.changeTimes(of: early, start: start.addingTimeInterval(600), end: end, calendar: calendar)
        #expect(throws: TimeEntryEditError.self) { try book.changeTimes(of: early, start: start, end: end, calendar: calendar) }
        try book.changeTimes(of: early, start: at(7), end: at(8), calendar: calendar)
        #expect(history.first == "7:00–8:00 Call")
    }

    // MARK: The running Time Entry

    @Test func theStartOfTheRunningTimeEntryCanBeChanged() throws {
        let running = try #require(book.runningTimeEntry)
        try book.update(running, start: at(10, 40), end: nil, description: "Fix login", project: acme)
        #expect(history == ["9:00–10:00 Fix login", "10:00–10:30 Read mail", "10:40– Fix login"])
        #expect(book.runningTimeEntry?.id == running.id)
    }

    @Test func theStartOfTheRunningTimeEntryMustNotOverlapOrLieInTheFuture() throws {
        let running = try #require(book.runningTimeEntry), mail = try entry(at: at(10))
        #expect(throws: TimeEntryEditError.overlaps(ConflictingTimeEntry(
            id: mail.id, activityDescription: "Read mail", start: at(10), end: at(10, 30)))) {
            try book.update(running, start: at(10, 29), end: nil, description: "Fix login", project: acme)
        }
        #expect(throws: TimeEntryEditError.inFuture) {
            try book.update(running, start: at(12, 1), end: nil, description: "Fix login", project: acme)
        }
        #expect(history == Self.unchanged)
    }

    @Test func theEndOfTheRunningTimeEntryCannotBeChanged() throws {
        #expect(throws: TimeEntryEditError.endOfRunning) {
            try book.update(try #require(book.runningTimeEntry), start: at(11), end: at(11, 30), description: "Fix login", project: acme)
        }
        #expect(history == Self.unchanged)
    }

    // MARK: Reassign

    @Test func reassigningMovesOneTimeEntryOnly() throws {
        try book.update(try entry(at: at(9)), start: at(9), end: at(10), description: "Client call", project: nil)
        #expect(history == ["9:00–10:00 Client call", "10:00–10:30 Read mail", "11:00– Fix login"])
        #expect(try entry(at: at(9)).activity?.project == nil)
    }

    @Test func reassigningReusesTheActivityAndRemovesTheOneLeftWithoutTimeEntries() throws {
        let mail = try #require(try entry(at: at(10)).activity)
        #expect(mail.descriptionText == "Read mail")
        try book.update(try entry(at: at(10)), start: at(10), end: at(10, 30), description: "Fix login", project: acme)
        #expect(history == ["9:00–10:00 Fix login", "10:00–10:30 Fix login", "11:00– Fix login"])
        #expect(book.activities.map(\.descriptionText) == ["Fix login"])
        #expect(book.suggestions(for: "mail").isEmpty)
    }

    // MARK: Create

    @Test func aTimeEntryIsCreatedInEmptySpaceReusingTheActivity() throws {
        let created = try book.createTimeEntry("Read mail", project: nil, start: at(10, 30), end: at(11, 0, second: 30))
        #expect(history == ["9:00–10:00 Fix login", "10:00–10:30 Read mail", "10:30–11:00 Read mail", "11:00– Fix login"])
        #expect(created.activity == (try entry(at: at(10)).activity))
        try book.createTimeEntry("Plan sprint", project: acme, start: at(8), end: at(8, 30))
        #expect(book.suggestions(for: "sprint").map(\.descriptionText) == ["Plan sprint"])
    }

    @Test func aNewTimeEntryMayStartOffTheQuarterHourAndLastLessThanHalfAnHour() throws {
        try book.createTimeEntry("Call", project: nil, start: at(8, 7), end: at(8, 11))
        #expect(history.first == "8:07–8:11 Call")
    }

    @Test func aNewTimeEntryObeysTheSameRules() throws {
        let mail = try entry(at: at(10))
        #expect(throws: TimeEntryEditError.overlaps(ConflictingTimeEntry(
            id: mail.id, activityDescription: "Read mail", start: at(10), end: at(10, 30)))) {
            try book.createTimeEntry("Call", project: nil, start: at(10, 15), end: at(10, 45))
        }
        #expect(throws: TimeEntryEditError.endNotAfterStart) {
            try book.createTimeEntry("Call", project: nil, start: at(10, 45), end: at(10, 45))
        }
        #expect(throws: TimeEntryEditError.inFuture) {
            try book.createTimeEntry("Call", project: nil, start: at(13), end: at(14))
        }
        #expect(history == Self.unchanged)
        #expect(!book.activities.contains { $0.descriptionText == "Call" })
    }

    @Test func aNewTimeEntryDefaultsToHalfAnHourFromTheQuarterHour() {
        #expect(book.defaultInterval(at: at(8, 10)) == DateInterval(start: at(8), end: at(8, 30)))
        #expect(book.defaultInterval(at: at(8, 20)) == DateInterval(start: at(8, 15), end: at(8, 45)))
        #expect(book.defaultInterval(at: at(8, 15)) == DateInterval(start: at(8, 15), end: at(8, 45)))
        #expect(book.defaultInterval(at: at(8, 14, second: 59)) == DateInterval(start: at(8), end: at(8, 30)))
    }

    @Test func theDefaultIntervalStartsWhereThePreviousTimeEntryEndsWhenTheQuarterHourIsTracked() throws {
        try book.update(try entry(at: at(10)), start: at(10), end: at(10, 20), description: "Read mail", project: nil)
        #expect(book.defaultInterval(at: at(10, 25)) == DateInterval(start: at(10, 20), end: at(10, 50)))
    }

    @Test func theDefaultIntervalEndsWhereAnEarlierNextTimeEntryStarts() {
        #expect(book.defaultInterval(at: at(10, 50)) == DateInterval(start: at(10, 45), end: at(11)))
    }

    @Test func theDefaultIntervalEndsNowAtTheLatest() throws {
        try book.stopTracking()
        clock.now = at(15, 20)
        #expect(book.defaultInterval(at: at(15, 10)) == DateInterval(start: at(15), end: at(15, 20)))
    }

    @Test func thereIsNoDefaultIntervalWhereTimeIsTrackedOrInTheFuture() {
        #expect(book.defaultInterval(at: at(9, 30)) == nil)
        #expect(book.defaultInterval(at: at(11, 30)) == nil)
        #expect(book.defaultInterval(at: at(13)) == nil)
    }

    // MARK: Split and merge

    @Test func splittingYieldsTwoAdjacentTimeEntriesOfTheSameActivity() throws {
        let login = try entry(at: at(9))
        let second = try book.split(login, at: at(9, 20))
        #expect(history == ["9:00–9:20 Fix login", "9:20–10:00 Fix login", "10:00–10:30 Read mail", "11:00– Fix login"])
        #expect(second.activity == login.activity)
        #expect(second.start == at(9, 20))
    }

    @Test func splittingTheRunningTimeEntryKeepsItsSecondPartRunning() throws {
        let second = try book.split(try #require(book.runningTimeEntry), at: at(11, 30))
        #expect(history.suffix(2) == ["11:00–11:30 Fix login", "11:30– Fix login"])
        #expect(book.runningTimeEntry == second)
    }

    @Test func aTimeEntryCanOnlyBeSplitInside() throws {
        for moment in [at(8), at(9), at(9, 0, second: 30), at(10)] {
            #expect(throws: TimeEntryEditError.splitOutside) { try book.split(try entry(at: at(9)), at: moment) }
        }
        #expect(throws: TimeEntryEditError.splitOutside) { try book.split(try entry(at: at(11)), at: at(12)) }
        #expect(history == Self.unchanged)
    }

    @Test func theDefaultSplitIsNearTheMiddle() throws {
        #expect(book.defaultSplit(of: try entry(at: at(10))) == at(10, 15))
        #expect(book.defaultSplit(of: try entry(at: at(11))) == at(11, 30))
        let onFiveMinutes = try book.createTimeEntry("Call", project: nil, start: at(7), end: at(7, 44))
        #expect(book.defaultSplit(of: onFiveMinutes) == at(7, 20))
        let short = try book.createTimeEntry("Call", project: nil, start: at(8, 1), end: at(8, 4))
        #expect(book.defaultSplit(of: short) == at(8, 2))
    }

    @Test func onlyDirectlyAdjacentTimeEntriesCanBeMerged() throws {
        let login = try entry(at: at(9)), mail = try entry(at: at(10)), running = try entry(at: at(11))
        #expect(book.adjacentTimeEntries(to: login).previous == nil)
        #expect(book.adjacentTimeEntries(to: login).next == mail)
        #expect(book.adjacentTimeEntries(to: mail).previous == login)
        #expect(book.adjacentTimeEntries(to: mail).next == nil)
        #expect(book.adjacentTimeEntries(to: running).previous == nil)
        #expect(book.adjacentTimeEntries(to: running).next == nil)
        for neighbour in [login, running] {
            #expect(throws: TimeEntryEditError.notAdjacent) { try book.merge(running, with: neighbour) }
        }
        #expect(history == Self.unchanged)
    }

    @Test func mergingUndoesASplit() throws {
        let login = try entry(at: at(9))
        let second = try book.split(login, at: at(9, 20))
        try book.merge(second, with: login)
        #expect(history == Self.unchanged)
    }

    @Test func mergingKeepsTheActivityMergedFromAndRemovesTheOtherOnceUnused() throws {
        try book.merge(try entry(at: at(9)), with: try entry(at: at(10)))
        #expect(history == ["9:00–10:30 Fix login", "11:00– Fix login"])
        #expect(book.activities.map(\.descriptionText) == ["Fix login"])
        #expect(book.suggestions(for: "mail").isEmpty)
    }

    @Test func mergingWithTheRunningTimeEntryKeepsItRunning() throws {
        let running = try #require(book.runningTimeEntry)
        let second = try book.split(running, at: at(11, 30))
        try book.merge(running, with: second)
        #expect(history == Self.unchanged)
        #expect(book.runningTimeEntry == running)
    }

    // MARK: Nearest neighbours

    static let calendar = TrackingTests.utc

    @Test func theNearestTimeEntriesAreFoundAcrossAGapIncludingARunningNextOne() throws {
        try book.createTimeEntry("Plan sprint", project: nil, start: at(7), end: at(8))
        let login = try entry(at: at(9)), mail = try entry(at: at(10)), running = try entry(at: at(11))
        #expect(book.nearestTimeEntries(to: login, calendar: Self.calendar).previous?.end == at(8))
        #expect(book.nearestTimeEntries(to: login, calendar: Self.calendar).next == mail)
        #expect(book.nearestTimeEntries(to: mail, calendar: Self.calendar).previous == login)
        #expect(book.nearestTimeEntries(to: mail, calendar: Self.calendar).next == running)
        #expect(book.nearestTimeEntries(to: running, calendar: Self.calendar).previous == mail)
        #expect(book.nearestTimeEntries(to: running, calendar: Self.calendar).next == nil)
    }

    /// Deletes the running Time Entry, which would last until then, to make room around midnight.
    func skipToTuesdayNoon() throws {
        try book.delete(try #require(book.runningTimeEntry))
        clock.now = at(24 + 12)
    }

    @Test func onlyTimeEntriesOnTheSameDayCountAsNearest() throws {
        try skipToTuesdayNoon()
        // Yesterday's ends at midnight, tomorrow's starts at midnight: neither lies on the Day.
        try book.createTimeEntry("Night shift", project: nil, start: at(-2), end: at(0))
        try book.createTimeEntry("Night shift", project: nil, start: at(24), end: at(25))
        #expect(book.nearestTimeEntries(to: try entry(at: at(9)), calendar: Self.calendar).previous == nil)
        #expect(book.nearestTimeEntries(to: try entry(at: at(10)), calendar: Self.calendar).next == nil)
    }

    @Test func aTimeEntrySpanningMidnightIsNearestOnBothDays() throws {
        try skipToTuesdayNoon()
        let night = try book.createTimeEntry("Night shift", project: nil, start: at(23), end: at(25))
        let breakfast = try book.createTimeEntry("Breakfast talk", project: nil, start: at(32), end: at(33))
        #expect(book.nearestTimeEntries(to: try entry(at: at(10)), calendar: Self.calendar).next == night)
        #expect(book.nearestTimeEntries(to: breakfast, calendar: Self.calendar).previous == night)
        #expect(book.nearestTimeEntries(to: night, calendar: Self.calendar).previous == (try entry(at: at(10))))
        #expect(book.nearestTimeEntries(to: night, calendar: Self.calendar).next == breakfast)
    }

    @Test func aTimeEntryEndingAtMidnightHasNoNextOne() throws {
        try skipToTuesdayNoon()
        let evening = try book.createTimeEntry("Deploy", project: nil, start: at(23), end: at(24))
        try book.createTimeEntry("Night shift", project: nil, start: at(24), end: at(25))
        #expect(book.nearestTimeEntries(to: evening, calendar: Self.calendar).next == nil)
    }

    @Test func aNewTimeEntryHasTheNeighboursOfItsOfferedInterval() throws {
        let offered = try #require(book.defaultInterval(at: at(10, 47)))
        #expect(book.nearestTimeEntries(to: offered, calendar: Self.calendar).previous == (try entry(at: at(10))))
        #expect(book.nearestTimeEntries(to: offered, calendar: Self.calendar).next == book.runningTimeEntry)
        let early = try #require(book.defaultInterval(at: at(7)))
        #expect(book.nearestTimeEntries(to: early, calendar: Self.calendar).previous == nil)
        #expect(book.nearestTimeEntries(to: early, calendar: Self.calendar).next == (try entry(at: at(9))))
    }

    // MARK: Delete

    @Test func anActivityDisappearsWithItsLastTimeEntry() throws {
        try book.delete(try entry(at: at(9)))
        #expect(history == ["10:00–10:30 Read mail", "11:00– Fix login"])
        #expect(book.suggestions(for: "login").count == 1)
        try book.delete(try entry(at: at(10)))
        #expect(book.activities.map(\.descriptionText) == ["Fix login"])
        #expect(book.suggestions(for: "mail").isEmpty)
    }

    @Test func anActivityDisappearsWhenItsTimeEntriesAreDeletedOneByOne() throws {
        try book.delete(try entry(at: at(9)))
        #expect(book.activities.count == 2)
        try book.delete(try entry(at: at(11)))
        #expect(history == ["10:00–10:30 Read mail"])
        #expect(book.activities.map(\.descriptionText) == ["Read mail"])
        #expect(book.suggestions(for: "login").isEmpty)
    }

    @Test func deletingTheRunningTimeEntryStopsTrackingAndTheReminderWaitsItsDelay() throws {
        try book.delete(try #require(book.runningTimeEntry))
        #expect(book.runningTimeEntry == nil)
        #expect(!book.isNoTimerReminderDue)
        clock.now = at(12, 10)
        #expect(book.isNoTimerReminderDue)
    }

    // MARK: Away Time

    @Test func editingTheTimeEntryTheUserLeftSoThatItEndsElsewhereDiscardsTheAwayTime() throws {
        for change in [{ try $0.delete($1) }, { try $0.split($1, at: $1.start.addingTimeInterval(600)) }] as [(ProjectBook, TimeEntry) throws -> Void] {
            let left = try book.start("Review", project: nil)
            clock.now.addTimeInterval(1800)
            book.screenLocked()
            clock.now.addTimeInterval(1800)
            book.screenUnlocked()
            #expect(book.pendingAwayTime != nil)
            try change(book, left)
            #expect(book.pendingAwayTime == nil)
        }
    }

    @Test func trackingTimeInsideTheAwayTimeByHandDiscardsIt() throws {
        book.screenLocked()
        clock.now = at(13)
        book.screenUnlocked()
        try book.delete(try entry(at: at(9)))
        #expect(book.pendingAwayTime != nil)
        try book.createTimeEntry("Lunch talk", project: nil, start: at(12, 15), end: at(12, 45))
        #expect(book.pendingAwayTime == nil)
    }

    // MARK: Persistence

    @Test func everyEditPersistsAcrossReopening() throws {
        let url = URL.temporaryDirectory.appending(path: "TimeEntryEditingTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        let clock = clock
        do {
            let book = try ProjectBook(url: url, clock: { clock.now })
            let acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
            let edited = try book.createTimeEntry("Fix login", project: nil, start: at(6), end: at(7))
            try book.update(edited, start: at(6, 15), end: at(6, 45), description: "Fix logout", project: acme)
            let split = try book.createTimeEntry("Write docs", project: nil, start: at(7), end: at(8))
            try book.split(split, at: at(7, 30))
            let merged = try book.createTimeEntry("Plan", project: nil, start: at(8), end: at(9))
            try book.merge(merged, with: try book.createTimeEntry("Call", project: nil, start: at(9), end: at(10)))
            try book.delete(try book.createTimeEntry("Mistake", project: nil, start: at(10), end: at(11)))
        }
        let reopened = try ProjectBook(url: url, clock: { clock.now })
        #expect(reopened.timeEntries.map(\.start) == [at(6, 15), at(7), at(7, 30), at(8)])
        #expect(reopened.timeEntries.map(\.end) == [at(6, 45), at(7, 30), at(8), at(10)])
        #expect(reopened.timeEntries.map { $0.activity?.descriptionText } == ["Fix logout", "Write docs", "Write docs", "Plan"])
        #expect(reopened.timeEntries.map { $0.activity?.project?.name } == ["Acme", nil, nil, nil])
        #expect(Set(reopened.activities.map(\.descriptionText)) == ["Fix logout", "Write docs", "Plan"])
    }
}
