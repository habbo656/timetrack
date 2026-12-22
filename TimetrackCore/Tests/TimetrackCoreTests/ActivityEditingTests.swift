import Foundation
import Testing
import TimetrackCore

/// Correcting Activities in the Report (spec #5, stories 54, 62 and 63; ticket #24). The history: "Fix login" @Acme
/// 9:00–10:00 and 11:00–12:00, "Read mail" 10:00–11:00, "Export" @Legacy (archived) running since 12:00.
@MainActor
struct ActivityEditingTests {
    let clock = TestClock(now: ReportTests.monday)
    let book: ProjectBook
    let acme: Project
    let legacy: Project

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        legacy = try book.createProject(name: "Legacy", description: nil, colorHex: "#8B5CF6")
        for (hour, text) in [(9, "Fix login @Acme"), (10, "Read mail"), (11, "Fix login @Acme"), (12, "Export @Legacy")] {
            clock.now = ReportTests.monday.addingTimeInterval(Double(hour * 3600))
            try book.submitInputLine(text)
        }
        clock.now.addTimeInterval(3600)
        try book.archive(legacy)
    }

    func activity(_ description: String) throws -> Activity {
        try #require(book.activities.first { $0.descriptionText == description })
    }

    /// The Activity of every Time Entry, as it would be typed.
    var history: [String] { book.timeEntries.map { $0.activity.map(book.inputText) ?? "?" } }

    // MARK: Changing

    @Test func changingAnActivityAppliesToAllItsTimeEntries() throws {
        let login = try activity("Fix login")
        try book.update(login, description: "Fix logout", project: nil)
        #expect(history == ["Fix logout", "Read mail", "Fix logout", "Export @Legacy"])
        #expect(try activity("Fix logout") == login)
        #expect(book.activities.count == 3)
        #expect(book.suggestions(for: "login").isEmpty)
    }

    @Test func savingAnActivityUnchangedIsNoCollision() throws {
        try book.update(try activity("Fix login"), description: "Fix login", project: acme)
        #expect(history == ["Fix login @Acme", "Read mail", "Fix login @Acme", "Export @Legacy"])
    }

    @Test func theSameDescriptionOnAnotherProjectIsNoCollision() throws {
        try book.update(try activity("Read mail"), description: "Fix login", project: nil)
        #expect(history == ["Fix login @Acme", "Fix login", "Fix login @Acme", "Export @Legacy"])
    }

    @Test func becomingAnExistingActivityAsksToMergeAndChangesNothing() throws {
        let mail = try activity("Read mail"), login = try activity("Fix login")
        #expect(throws: ActivityCollision(existingID: login.id, description: "Fix login")) {
            try book.update(mail, description: "Fix login", project: acme)
        }
        #expect(history == ["Fix login @Acme", "Read mail", "Fix login @Acme", "Export @Legacy"])
    }

    @Test func confirmedMergingMovesAllTimeEntriesToTheExistingActivity() throws {
        let login = try activity("Fix login"), mail = try activity("Read mail")
        try book.update(login, description: "Read mail", project: nil, merging: true)
        #expect(history == ["Read mail", "Read mail", "Read mail", "Export @Legacy"])
        #expect(book.timeEntries[0].activity == mail)
        #expect(Set(book.activities.map(\.descriptionText)) == ["Read mail", "Export"])
        #expect(book.suggestions(for: "login").isEmpty)
    }

    @Test func theRunningActivityKeepsRunningWhenChangedOrMerged() throws {
        let running = try #require(book.runningTimeEntry)
        try book.update(try activity("Export"), description: "Export data", project: legacy)
        #expect(book.runningTimeEntry?.activity?.descriptionText == "Export data")
        try book.update(try activity("Export data"), description: "Read mail", project: nil, merging: true)
        #expect(book.runningTimeEntry == running)
        #expect(running.activity?.descriptionText == "Read mail")
    }

    @Test func changesAndMergesPersistAcrossReopening() throws {
        let url = URL.temporaryDirectory.appending(path: "ActivityEditingTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        let clock = clock, nine = ReportTests.monday.addingTimeInterval(9 * 3600)
        do {
            let book = try ProjectBook(url: url, clock: { clock.now })
            let acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
            for (index, text) in ["Typo", "Plan", "Plam"].enumerated() {
                let start = nine.addingTimeInterval(Double(index) * 600)
                try book.createTimeEntry(text, project: nil, start: start, end: start.addingTimeInterval(600))
            }
            func activity(_ description: String) throws -> Activity {
                try #require(book.activities.first { $0.descriptionText == description })
            }
            try book.update(try activity("Typo"), description: "Fixed", project: acme)
            try book.update(try activity("Plam"), description: "Plan", project: nil, merging: true)
        }
        let reopened = try ProjectBook(url: url, clock: { clock.now })
        #expect(reopened.timeEntries.map { $0.activity.map(reopened.inputText) } == ["Fixed @Acme", "Plan", "Plan"])
        #expect(reopened.activities.count == 2)
    }

    // MARK: Typing

    @Test func anActivityIsTypedLikeTheInputLineButStopIsNone() {
        #expect(book.parseActivity("Fix  logout @acme") == .success(ParsedActivity(description: "Fix logout", project: acme)))
        #expect(book.parseActivity("stop") == .failure(.missingDescription))
        #expect(book.parseActivity("Fix @nope") == .failure(.unknownProject("nope")))
    }

    @Test func anActivityKeepsItsArchivedProjectWhileEdited() throws {
        let text = book.inputText(for: try activity("Export"))
        #expect(text == "Export @Legacy")
        #expect(book.parseActivity(text) == .failure(.unknownProject("Legacy")))
        #expect(book.parseActivity(text, keeping: legacy) == .success(ParsedActivity(description: "Export", project: legacy)))
    }
}
