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

    // MARK: @Project completion at the cursor, marked by "|"

    func split(_ marked: String) -> (text: String, cursor: String.Index) {
        let cursor = marked.firstIndex(of: "|")!
        var text = marked
        text.remove(at: cursor)
        return (text, String.Index(utf16Offset: cursor.utf16Offset(in: marked), in: text))
    }

    func completionsAtCursor(_ marked: String) -> [String] {
        let (text, cursor) = split(marked)
        return data.projectCompletions(for: text, at: cursor).map(\.name)
    }

    @Test func atWordAtTheCursorCompletesAnywhereInTheText() {
        #expect(completionsAtCursor("Fix @in|") == ["Internal"])
        #expect(completionsAtCursor("Fix @in| login") == ["Internal"])
        #expect(completionsAtCursor("@i|n login") == ["Internal"])
        #expect(completionsAtCursor("Fix @| login") == ["Acme", "Internal", "Website"])
        #expect(completionsAtCursor("Export @leg| now").isEmpty) // archived
    }

    @Test func noCompletionWithTheCursorOutsideTheAtWord() {
        #expect(completionsAtCursor("Fix| @in").isEmpty)
        #expect(completionsAtCursor("Fix |@in").isEmpty)
        #expect(completionsAtCursor("Fix @in |").isEmpty)
        #expect(completionsAtCursor("Fix @in lo|gin").isEmpty)
        #expect(completionsAtCursor("|").isEmpty)
    }

    func completing(_ name: String, in marked: String) -> String {
        let (text, cursor) = split(marked)
        var completed = data.completingProject(project(name), in: text, at: cursor)
        completed.text.insert("|", at: completed.cursor)
        return completed.text
    }

    @Test func completingAtTheCursorKeepsTheRestAndPutsTheCursorAfterTheName() {
        #expect(completing("Acme", in: "Fix @ac| login") == "Fix @Acme| login")
        #expect(completing("Acme", in: "@a|c  Größe 👩‍💻 fix") == "@Acme|  Größe 👩‍💻 fix")
        #expect(completing("Acme", in: "👩‍💻 fix @ac|") == "👩‍💻 fix @Acme|")
    }

    @Test func completingReplacesAnotherProjectInTheText() {
        #expect(completing("Website", in: "Fix login @Acme @We|") == "Fix login @Website|")
        #expect(completing("Website", in: "@acme Fix @We| login") == "Fix @Website| login")
        #expect(completing("Website", in: "@We| Fix login @Acme") == "@Website| Fix login")
        #expect(completing("Website", in: "Export @Legacy @We|") == "Export @Website|") // archived, valid while editing
    }

    @Test func completingKeepsAtWordsThatNameNoProject() {
        #expect(completing("Website", in: "Ask @someone @We|") == "Ask @someone @Website|")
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
