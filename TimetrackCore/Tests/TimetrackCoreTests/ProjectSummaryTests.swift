import Foundation
import Testing
import TimetrackCore

/// The Project Summaries' settings (spec #5, stories 72 and 73; ticket #25).
@MainActor
struct SummarySettingsTests {
    @Test func theLanguageDefaultsToEnglishAndThePromptToTheDefault() throws {
        let book = try ProjectBook(inMemory: true)
        #expect(book.summaryLanguage == .english)
        #expect(book.summaryPrompt == ProjectBook.defaultSummaryPrompt)
        #expect(!book.summaryPrompt.isEmpty)
    }

    @Test func languageAndPromptPersistAcrossReopening() throws {
        let url = URL.temporaryDirectory.appending(path: "ProjectSummaryTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let book = try ProjectBook(url: url)
            try book.setSummaryLanguage(.german)
            try book.setSummaryPrompt("Write one bullet point.")
        }
        let reopened = try ProjectBook(url: url)
        #expect(reopened.summaryLanguage == .german)
        #expect(reopened.summaryPrompt == "Write one bullet point.")
        try reopened.setSummaryPrompt(ProjectBook.defaultSummaryPrompt)
        #expect(try ProjectBook(url: url).summaryPrompt == ProjectBook.defaultSummaryPrompt)
    }
}

/// Project Summaries written by hand, and when they are outdated (stories 67, 68, 70 and 71).
@MainActor
struct ProjectSummaryTests {
    static let monday = TrackingTests.monday // 2026-12-14 00:00 UTC
    let calendar = TrackingTests.utc
    let clock = TestClock(now: monday.addingTimeInterval(9 * 3600))
    let book: ProjectBook
    let acme: Project

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
    }

    func at(day: Int = 0, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        Self.monday.addingTimeInterval(Double(day * 86_400 + hour * 3600 + minute * 60))
    }

    /// Tracks `text` from `start` to `end` (`nil`: keeps running).
    func track(_ text: String, from start: Date, to end: Date?) throws {
        clock.now = start
        try book.submitInputLine(text)
        guard let end else { return }
        clock.now = end
        try book.stopTracking()
    }

    func summary(day: Int = 0, _ project: Project?) -> ProjectSummary? {
        book.report(days: [at(day: day)], calendar: calendar, roundingGridMinutes: 15, runningUntil: clock.now)[0]
            .projects.first { $0.project == project }?.summary
    }

    func write(_ text: String, day: Int = 0, _ project: Project?) throws {
        try book.setProjectSummary(text, day: at(day: day, 12), project: project, calendar: calendar)
    }

    @Test func aSummaryIsWrittenByHandPerDayAndProjectOneBulletPerLine() throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try track("Read mail", from: at(10), to: at(11))
        try track("Fix login @Acme", from: at(day: 1, 9), to: at(day: 1, 10))
        #expect(summary(acme) == nil)

        try write("• Shipped it\n\n- Wrote docs \n", acme)
        try write("Sorted mail", nil)

        #expect(summary(acme)?.bullets == ["Shipped it", "Wrote docs"])
        #expect(summary(acme)?.isEdited == true)
        #expect(summary(acme)?.isOutdated == false)
        #expect(summary(nil)?.bullets == ["Sorted mail"])
        #expect(summary(day: 1, acme) == nil)
    }

    @Test func anEmptyTextRemovesTheSummary() throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try write("Shipped it", acme)
        try write(" \n", acme)
        #expect(summary(acme) == nil)
    }

    @Test func summariesPersist() throws {
        let url = URL.temporaryDirectory.appending(path: "ProjectSummaryTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let book = try ProjectBook(url: url, clock: { at(18) })
            try book.createTimeEntry("Read mail", project: nil, start: at(9), end: at(10))
            try book.setProjectSummary("Sorted mail", day: at(), project: nil, calendar: calendar)
        }
        let reopened = try ProjectBook(url: url)
        let day = reopened.report(days: [at()], calendar: calendar, roundingGridMinutes: 15, runningUntil: at(18))[0]
        #expect(day.projects.first?.summary?.bullets == ["Sorted mail"])
        #expect(day.projects.first?.summary?.isOutdated == false)
    }

    @Test func aSummaryIsOutdatedOnceItsTimeEntriesChangeAndNoOther() throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try track("Read mail", from: at(10), to: at(11))
        try write("Shipped it", acme)
        try write("Sorted mail", nil)

        try track("Review @Acme", from: at(12), to: at(13))

        #expect(summary(acme)?.isOutdated == true)
        #expect(summary(acme)?.isEdited == true)
        #expect(summary(nil)?.isOutdated == false)

        try write("Shipped and reviewed it", acme)
        #expect(summary(acme)?.isOutdated == false)
    }

    @Test func changedTimesAndARenamedActivityOutdateASummary() throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        let entry = try #require(book.timeEntries.first)
        try write("Shipped it", acme)
        try book.update(entry, start: at(9, 30), end: nil, description: "Fix login", project: acme)
        #expect(summary(acme)?.isOutdated == true)
        // Undone by hand: the summary matches again.
        try book.update(entry, start: at(9), end: nil, description: "Fix login", project: acme)
        #expect(summary(acme)?.isOutdated == false)

        try book.update(#require(entry.activity), description: "Fix logout", project: acme)
        #expect(summary(acme)?.isOutdated == true)
    }

    @Test func aRunningTimeEntryOutdatesASummaryWhenItEndsNotWhileItRuns() throws {
        try track("Fix login @Acme", from: at(9), to: nil)
        clock.now = at(10)
        try write("Shipping it", acme)
        clock.now = at(11)
        #expect(summary(acme)?.isOutdated == false)
        try book.stopTracking()
        #expect(summary(acme)?.isOutdated == true)
    }

    @Test func changingThePromptOrLanguageOutdatesNothing() throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try write("Shipped it", acme)
        try book.setSummaryPrompt("Be brief.")
        try book.setSummaryLanguage(.german)
        #expect(summary(acme)?.isOutdated == false)
    }

    @Test func savingASummaryUnchangedKeepsItAsItIs() throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try write("Shipped it", acme)
        try track("Review @Acme", from: at(12), to: at(13))
        try write("Shipped it\n", acme)
        #expect(summary(acme)?.isOutdated == true)
    }

    @Test func aDeletedProjectTakesItsSummariesAlong() throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try write("Shipped it", acme)
        try book.delete(#require(book.timeEntries.first))
        let id = acme.id
        try book.delete(acme)
        let again = try book.createProject(id: id, name: "Acme", description: nil, colorHex: "#3B82F6")
        try track("Fix login @Acme", from: at(9), to: at(10))
        #expect(summary(again) == nil)
    }

    @Test func aTimeEntryRunningPastMidnightOutdatesOnlyTheDayItEndsOn() throws {
        try track("Deploy @Acme", from: at(22), to: nil)
        clock.now = at(day: 1, 1)
        try write("Deployed", acme)
        try write("Deployed on", day: 1, acme)
        clock.now = at(day: 1, 2)
        try book.stopTracking()
        #expect(summary(acme)?.isOutdated == false)
        #expect(summary(day: 1, acme)?.isOutdated == true)
    }
}
