import Foundation
import Testing
import TimetrackMockData

/// The prototype's input line on mock data: parsing, suggestions, `@Project` completion, start and stop.
struct InputLineTests {
    static let now = MockDataTests.date(2026, 12, 16, 15, 0)
    let data = MockData.make(now: InputLineTests.now)

    func project(_ name: String) -> MockProject {
        data.projects.first { $0.name == name }!
    }

    @Test func projectNamesAreSingleWordsWithOptionalDescription() {
        #expect(data.projects.allSatisfy { !$0.name.contains(" ") })
        #expect(project("Acme").description == "Acme Portal")
        #expect(data.projects.contains { $0.description == nil })
    }

    // MARK: Parsing

    @Test func plainTextStartsAnActivityWithoutProject() {
        #expect(data.parseInputLine("  Write   release notes ") == .success(.start(description: "Write release notes", projectID: nil)))
    }

    @Test func atNameAnywhereAssignsTheProjectCaseInsensitively() {
        let acme = project("Acme").id
        #expect(data.parseInputLine("@acme Fix login") == .success(.start(description: "Fix login", projectID: acme)))
        #expect(data.parseInputLine("Fix @ACME login") == .success(.start(description: "Fix login", projectID: acme)))
    }

    @Test func unknownOrArchivedProjectIsAnError() {
        #expect(data.parseInputLine("Fix login @Acmee") == .failure(.unknownProject("Acmee")))
        #expect(data.parseInputLine("Export @legacy") == .failure(.unknownProject("legacy")))
    }

    @Test func moreThanOneProjectIsAnError() {
        #expect(data.parseInputLine("@Acme Fix @Internal") == .failure(.multipleProjects))
        #expect(data.parseInputLine("@Acme Fix @acme") == .success(.start(description: "Fix", projectID: project("Acme").id)))
    }

    @Test func stopStopsTracking() {
        #expect(data.parseInputLine(" Stop ") == .success(.stop))
        #expect(data.parseInputLine("stop the build") == .success(.start(description: "stop the build", projectID: nil)))
    }

    @Test func emptyLineOrProjectAloneCannotBeSubmitted() {
        #expect(data.parseInputLine("   ") == .failure(.empty))
        #expect(data.parseInputLine("@Acme") == .failure(.missingDescription))
    }

    // MARK: Suggestions

    func suggestions(_ text: String) -> [String] {
        data.activitySuggestions(for: text).map(\.description)
    }

    /// Wednesday 15:00: "Checkout API" runs since 14:20, after this morning's review and planning; "Support tickets"
    /// was last used yesterday afternoon. Monday's "Data export script" is on the archived Project;
    /// "Production hotfix" (last Thursday) is the ninth most recent and falls off.
    @Test func emptyLineSuggestsTheEightMostRecentActivities() {
        #expect(suggestions("") == [
            "Checkout API", "Code review PR 42", "Sprint planning", "Support tickets",
            "Landing page layout", "Sort emails", "Content migration", "Team standup",
        ])
    }

    @Test func suggestionsMatchSubstringsOfDescriptionAndProject() {
        #expect(suggestions("REVIEW") == ["Code review PR 42"])
        #expect(suggestions("tern") == ["Support tickets", "Team standup"]) // Project "Internal"
        #expect(suggestions("relaunch") == ["Landing page layout", "Content migration"]) // "Website Relaunch"
        #expect(suggestions("export").isEmpty) // only on the archived Project
    }

    @Test func atWordNarrowsSuggestionsToMatchingProjects() {
        #expect(suggestions("@web") == ["Landing page layout", "Content migration"])
        #expect(suggestions("api @acme") == ["Checkout API"])
    }

    // MARK: @Project completion

    func completions(_ text: String) -> [String] {
        data.projectCompletions(for: text).map(\.name)
    }

    @Test func atWordBeingTypedCompletesNonArchivedProjectNames() {
        #expect(completions("Fix @") == ["Acme", "Internal", "Website"])
        #expect(completions("Fix @IN") == ["Internal"])
        #expect(completions("Export @leg").isEmpty) // archived
        #expect(completions("Fix @xyz").isEmpty)
    }

    @Test func noCompletionOnceTheWordIsFinished() {
        #expect(completions("Fix @acme").isEmpty) // exact and only match
        #expect(completions("Fix @ac ").isEmpty) // cursor has left the word
        #expect(completions("Fix login").isEmpty)
    }

    @Test func completingReplacesTheWordBeingTyped() {
        #expect(data.completingProject(project("Acme"), in: "Fix @ac") == "Fix @Acme ")
        #expect(data.completingProject(project("Acme"), in: "@") == "@Acme ")
    }

    // MARK: Start and stop

    func running(_ data: MockDataSet) -> (description: String, projectID: MockProject.ID?, start: Date)? {
        data.runningTimeEntry.flatMap { entry in
            data.activity(entry.activityID).map { ($0.description, $0.projectID, entry.start) }
        }
    }

    @Test func startingEndsTheRunningTimeEntryAndReusesAnExistingActivity() {
        let later = Self.now.addingTimeInterval(5 * 60)
        let previous = data.runningTimeEntry!
        let started = data.startingActivity(description: "Support tickets", projectID: project("Internal").id, at: later)

        #expect(started.timeEntries.first { $0.id == previous.id }?.end == later)
        #expect(running(started)?.description == "Support tickets")
        #expect(running(started)?.start == later)
        #expect(started.activities.count == data.activities.count)
    }

    @Test func startingANewCombinationCreatesAnActivity() {
        let started = data.startingActivity(description: "Support tickets", projectID: nil, at: Self.now)
        #expect(started.activities.count == data.activities.count + 1)
        #expect(running(started)?.projectID == nil)
    }

    /// With the clock pinned by `--now`, start and stop happen at the same moment in the prototype.
    @Test func aTimeEntryEndedAtItsStartIsDiscardedWithItsEmptyActivity() {
        let stopped = data
            .startingActivity(description: "Brand new", projectID: nil, at: Self.now)
            .stoppingTracking(at: Self.now)

        #expect(stopped.runningTimeEntry == nil)
        #expect(stopped.timeEntries.allSatisfy { entry in entry.end.map { $0 > entry.start } ?? true })
        #expect(!stopped.activities.contains { $0.description == "Brand new" })
    }
}
