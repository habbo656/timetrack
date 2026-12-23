import Foundation
import Testing
import TimetrackCore

/// The Report as Markdown for the clipboard (spec #5, story 86; ticket #26).
@MainActor
struct MarkdownExportTests {
    static let monday = TrackingTests.monday // 2026-12-14 00:00 UTC
    let calendar = TrackingTests.utc
    let clock = TestClock(now: monday.addingTimeInterval(9 * 3600))
    let book: ProjectBook
    let acme: Project

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        acme = try book.createProject(name: "Acme", description: "Acme Portal", colorHex: "#3B82F6")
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

    func write(_ text: String, day: Int = 0, _ project: Project?) throws {
        try book.setProjectSummary(text, day: at(day: day), project: project, calendar: calendar)
    }

    func export(_ period: ReportPeriod = .week, days: Range<Int> = 0..<7) throws -> String {
        try book.markdownExport(days: days.map { at(day: $0) }, period: period, calendar: calendar,
                                roundingGridMinutes: 15, runningUntil: clock.now)
    }

    /// The export with this template.
    func render(_ template: String, _ period: ReportPeriod = .week) throws -> String {
        try book.setExportTemplate(template)
        return try export(period)
    }

    // MARK: One Project Summary

    @Test func oneProjectSummaryIsAMarkdownListOfItsBulletPoints() throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try write("Repaired the login\nWrote docs", acme)
        let summary = book.report(days: [at()], calendar: calendar, roundingGridMinutes: 15, runningUntil: clock.now)[0]
            .projects[0].summary
        #expect(summary?.markdown == "- Repaired the login\n- Wrote docs")
    }

    // MARK: The default template

    @Test func aWeekListsItsTrackedDaysWithProjectSummariesAndActivities() throws {
        try track("Fix login @Acme", from: at(9), to: at(10, 50))
        try track("Read mail", from: at(11), to: at(11, 20))
        try track("Plan sprint @Acme", from: at(day: 2, 9), to: at(day: 2, 17))
        try write("Repaired the login\nWrote docs", acme)
        try write("Sorted mail", nil)

        #expect(try export() == """
            ## Monday, 14 December 2026

            Tracked: 2:00 / Target: 8:00

            ### Acme · Acme Portal (1:45)

            - Repaired the login
            - Wrote docs

            ### No Project (0:15)

            - Sorted mail

            | Project | Activity | Duration |
            | --- | --- | ---: |
            | Acme | Fix login | 1:50 |
            | No Project | Read mail | 0:20 |

            ## Wednesday, 16 December 2026

            Tracked: 8:00 / Target: 8:00

            ### Acme · Acme Portal (8:00)

            | Project | Activity | Duration |
            | --- | --- | ---: |
            | Acme | Plan sprint | 8:00 |
            """)
    }

    @Test func aDayHasTheActivitiesTableAndAMonthHasNot() throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try write("Repaired the login", acme)
        #expect(try export(.day, days: 0..<1).hasSuffix("| Acme | Fix login | 1:00 |"))
        #expect(try export(.month) == """
            ## Monday, 14 December 2026

            Tracked: 1:00 / Target: 8:00

            ### Acme · Acme Portal (1:00)

            - Repaired the login
            """)
    }

    @Test func onlyTheGivenDaysAreExported() throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try track("Read mail", from: at(day: 5, 9), to: at(day: 5, 10))
        #expect(try !export(days: 0..<5).contains("Read mail"))
        #expect(try export(days: 1..<5) == "")
    }

    @Test func datesAndFixedWordsAreInTheSummaryLanguage() throws {
        try book.setSummaryLanguage(.german)
        try track("Read mail", from: at(9), to: at(10))
        #expect(try export() == """
            ## Montag, 14. Dezember 2026

            Erfasst: 1:00 / Soll: 8:00

            ### Ohne Projekt (1:00)

            | Projekt | Aktivität | Dauer |
            | --- | --- | ---: |
            | Ohne Projekt | Read mail | 1:00 |
            """)
    }

    // MARK: The user's own template

    @Test func aTemplateCanListTimeEntriesInTheOrderTheyWereTracked() throws {
        try track("Fix login @Acme", from: at(9), to: at(9, 50))
        try track("Read mail", from: at(9, 50), to: at(10))
        try track("Fix login @Acme", from: at(10), to: nil)
        clock.now = at(10, 5)
        #expect(try render("""
            {{#days}}
            {{#timeEntries}}
            {{start}}–{{end}} {{activity}} ({{project}}, {{duration}})
            {{/timeEntries}}
            {{/days}}
            """) == """
            09:00–09:50 Fix login (Acme, 0:50)
            09:50–10:00 Read mail (No Project, 0:10)
            10:00–now Fix login (Acme, 0:05)
            """)
    }

    @Test func sectionsNestAndSeeTheSurroundingVariables() throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try write("One\nTwo", acme)
        #expect(try render("{{#days}}{{#projects}}{{#summary}}{{project}}/{{ bullet }}/{{tracked}} {{/summary}}{{/projects}}{{/days}}.")
            == "Acme/One/1:00 Acme/Two/1:00 .")
    }

    @Test func aProjectListsItsOwnActivities() throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try track("Read mail", from: at(10), to: at(11))
        #expect(try render("{{#days}}{{#projects}}{{project}}:{{#activities}} {{activity}}{{/activities}}; {{/projects}}{{/days}}")
            == "Acme: Fix login; No Project: Read mail; ")
    }

    @Test func conditionsDependOnFlagsAndEmptyValues() throws {
        try book.addDaysOff(from: at(), to: at(), calendar: calendar)
        try track("Read mail", from: at(9), to: at(10))
        let template = """
            {{#isDay}}day{{/isDay}}{{#isWeek}}week{{/isWeek}}{{#isMonth}}month{{/isMonth}}
            {{#days}}
            {{#isDayOff}}off{{/isDayOff}} {{difference}}
            {{#projects}}
            {{^summary}}no summary{{/summary}}{{^projectDescription}}, no description{{/projectDescription}}
            {{/projects}}
            {{/days}}
            """
        #expect(try render(template, .day) == "day\noff +1:00\nno summary, no description")
        #expect(try render(template, .month).hasPrefix("month\n"))
    }

    @Test func aPipeDoesNotBreakATableRow() throws {
        try track("Fix a|b", from: at(9), to: at(10))
        #expect(try render("{{#days}}\n{{#activities}}\n- {{activity}}\n| {{activity}} |\n{{/activities}}\n{{/days}}")
            == "- Fix a|b\n| Fix a\\|b |")
        #expect(try render("{{#days}}\n{{#activities}}| {{activity}} |{{/activities}}\n{{/days}}") == "| Fix a\\|b |")
    }

    @Test func windowsLineEndsAreSingleLineBreaks() throws {
        try track("Read mail", from: at(9), to: at(10))
        #expect(try render("{{#days}}\r\na\r\nb\r\n{{/days}}") == "a\nb")
        #expect(ProjectBook.exportTemplateError("a\r\nb\r\n{{dat}}")?.line == 3)
    }

    @Test func everyVariableHasAValue() throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try write("Shipped it", acme)
        #expect(try render("""
            {{#days}}
            {{date}} {{tracked}} {{target}} {{difference}}{{^isDayOff}}{{^isDay}}{{^isMonth}}{{#isWeek}} week{{/isWeek}}{{/isMonth}}{{/isDay}}{{/isDayOff}}
            {{#projects}}
            {{project}} {{projectDescription}} {{duration}}{{#summary}} {{bullet}}{{/summary}}
            {{#activities}}
            {{project}} {{projectDescription}} {{activity}} {{duration}}
            {{/activities}}
            {{/projects}}
            {{#activities}}
            {{project}} {{projectDescription}} {{activity}} {{duration}}
            {{/activities}}
            {{#timeEntries}}
            {{start}} {{end}} {{project}} {{projectDescription}} {{activity}} {{duration}}
            {{/timeEntries}}
            {{/days}}
            """) == """
            Monday, 14 December 2026 1:00 8:00 −7:00 week
            Acme Acme Portal 1:00 Shipped it
            Acme Acme Portal Fix login 1:00
            Acme Acme Portal Fix login 1:00
            09:00 10:00 Acme Acme Portal Fix login 1:00
            """)
    }

    @Test func textThatLooksLikeATagIsInsertedAsItIs() throws {
        try track("Fix {{date}}", from: at(9), to: at(10))
        #expect(try render("{{#days}}{{#activities}}{{activity}}{{/activities}}{{/days}}") == "Fix {{date}}")
    }

    @Test(arguments: [
        ("Hello\n{{#days}}\n{{dat}}\n{{/days}}", ExportTemplateError(line: 3, reason: .unknownName("dat"))),
        // `date` belongs to a Day.
        ("{{date}}", ExportTemplateError(line: 1, reason: .unknownName("date"))),
        ("{{days}}", ExportTemplateError(line: 1, reason: .needsSection("days"))),
        ("{{isDay}}", ExportTemplateError(line: 1, reason: .needsSection("isDay"))),
        ("a\n{{#days}}\n{{date}}", ExportTemplateError(line: 2, reason: .unclosedSection("days"))),
        ("{{/days}}", ExportTemplateError(line: 1, reason: .unexpectedEnd("days"))),
        ("{{#days}}{{#projects}}{{/days}}{{/projects}}", ExportTemplateError(line: 1, reason: .unexpectedEnd("days"))),
        ("{{#days}}\n{{date\n{{/days}}", ExportTemplateError(line: 2, reason: .unclosedTag)),
    ])
    func aFaultyTemplateIsRefusedWithTheLineOfItsError(template: String, error: ExportTemplateError) throws {
        #expect(ProjectBook.exportTemplateError(template) == error)
        #expect(throws: error) { try render(template) }
    }

    @Test(arguments: SummaryLanguage.allCases)
    func theDefaultTemplateHasNoError(language: SummaryLanguage) {
        #expect(ProjectBook.exportTemplateError(ProjectBook.defaultExportTemplate(language)) == nil)
    }

    // MARK: The stored template

    @Test func theTemplatePersistsAcrossReopening() throws {
        let url = URL.temporaryDirectory.appending(path: "MarkdownExportTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do { try ProjectBook(url: url).setExportTemplate("{{#days}}{{date}}{{/days}}") }
        #expect(try ProjectBook(url: url).exportTemplate == "{{#days}}{{date}}{{/days}}")
    }

    @Test func theDefaultTemplateFollowsTheSummaryLanguageAndAnOwnOneStays() throws {
        #expect(book.exportTemplate == ProjectBook.defaultExportTemplate(.english))
        // Setting the default is a reset, not an own template.
        try book.setExportTemplate("Own")
        try book.setExportTemplate(ProjectBook.defaultExportTemplate(.english))
        try book.setSummaryLanguage(.german)
        #expect(book.exportTemplate == ProjectBook.defaultExportTemplate(.german))
        try book.setExportTemplate("Own")
        try book.setSummaryLanguage(.english)
        #expect(book.exportTemplate == "Own")
    }
}
