import Foundation
import Testing
import TimetrackCore

/// Input Line suggestions from the Activity history (spec #5, story 8; ticket #17) through the public API,
/// on an in-memory store with an injected clock.
@MainActor
struct SuggestionTests {
    let clock = TestClock(now: TrackingTests.monday.addingTimeInterval(9 * 3600))
    let book: ProjectBook

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        try book.createProject(name: "Acme", description: "Acme Portal", colorHex: "#3B82F6")
        try book.createProject(name: "Internal", description: nil, colorHex: "#10B981")
    }

    /// Tracks each line for ten minutes, in order, then stops.
    func track(_ lines: String...) throws {
        for line in lines {
            try book.submitInputLine(line)
            clock.now.addTimeInterval(10 * 60)
        }
        try book.stopTracking()
    }

    func suggested(_ text: String) -> [String] {
        book.suggestions(for: text).map { activity in
            [activity.descriptionText, activity.project.map { "@\($0.name)" }].compactMap { $0 }.joined(separator: " ")
        }
    }

    @Test func matchesASubstringOfTheDescriptionIgnoringCase() throws {
        try track("Fix login @Acme", "Write release notes", "Team meeting @Internal")
        #expect(suggested("LOGI") == ["Fix login @Acme"])
        #expect(suggested("e no") == ["Write release notes"])
    }

    @Test func matchesASubstringOfTheProjectNameOrDescription() throws {
        try track("Fix login @Acme", "Write release notes", "Team meeting @Internal")
        #expect(suggested("intern") == ["Team meeting @Internal"])
        #expect(suggested("portal") == ["Fix login @Acme"])
    }

    @Test func aPrefixLimitsTheSuggestions() throws {
        try track("Meeting: Team standup @Internal", "Fix standup page @Acme", "Meeting: Planning @Acme")
        func descriptions(_ text: String) -> [String] { book.suggestions(for: text, startingWith: "Meeting: ").map(\.descriptionText) }
        #expect(descriptions("") == ["Meeting: Planning", "Meeting: Team standup"])
        #expect(descriptions("stand") == ["Meeting: Team standup"])
        #expect(descriptions("@acme") == ["Meeting: Planning"])
    }

    @Test func mostRecentlyUsedComeFirst() throws {
        try track("Fix login @Acme", "Write release notes", "Team meeting @Internal", "Fix login @Acme")
        #expect(suggested("") == ["Fix login @Acme", "Team meeting @Internal", "Write release notes"])
    }

    @Test func theRunningActivityCountsAsUsedNow() throws {
        try track("Write release notes", "Fix login @Acme")
        try book.submitInputLine("Write release notes")
        clock.now.addTimeInterval(5 * 60)
        #expect(suggested("") == ["Write release notes", "Fix login @Acme"])
    }

    /// The order is kept between two keystrokes.
    @Test func everyChangeOfTheHistoryChangesTheOrderAtOnce() throws {
        try track("Fix login @Acme", "Write release notes")
        #expect(suggested("") == ["Write release notes", "Fix login @Acme"])
        try book.submitInputLine("Fix login @Acme")
        #expect(suggested("") == ["Fix login @Acme", "Write release notes"])
        try book.stopTracking()
        #expect(suggested("") == ["Write release notes", "Fix login @Acme"])
        try book.delete(try #require(book.timeEntries.last))
        #expect(suggested("") == ["Fix login @Acme"])
        try book.rename(try #require(book.projects.first), to: "Customer")
        #expect(suggested("") == ["Fix login @Customer"])
    }

    @Test func atMostEightAreSuggested() throws {
        for number in 1...10 { try track("Ticket \(number)") }
        #expect(suggested("ticket") == (3...10).reversed().map { "Ticket \($0)" })
    }

    @Test func anAtWordKeepsActivitiesWhoseProjectNameStartsWithIt() throws {
        try track("Fix login @Acme", "Fix login", "Fix login @Internal", "Plan sprint @Acme")
        #expect(suggested("fix @ac") == ["Fix login @Acme"])
        #expect(suggested("@ACME") == ["Plan sprint @Acme", "Fix login @Acme"])
        #expect(suggested("@") == ["Plan sprint @Acme", "Fix login @Internal", "Fix login", "Fix login @Acme"])
    }

    @Test func activitiesOfArchivedProjectsAreNotSuggested() throws {
        try track("Fix login @Acme", "Team meeting @Internal")
        try book.archive(try #require(book.projects.first { $0.name == "Acme" }))
        #expect(suggested("") == ["Team meeting @Internal"])
    }

    @Test func startingASuggestionResumesThatActivity() throws {
        try track("Fix login @Acme", "Write release notes")
        let suggestion = try #require(book.suggestions(for: "login").first)

        try book.start(suggestion)

        #expect(book.runningTimeEntry?.activity == suggestion)
        #expect(book.runningTimeEntry?.start == clock.now)
        #expect(suggestion.timeEntries.count == 2)
        #expect(book.activities.count == 2)
    }
}
