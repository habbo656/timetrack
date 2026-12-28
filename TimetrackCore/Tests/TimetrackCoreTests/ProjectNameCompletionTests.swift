import Foundation
import Testing
import TimetrackCore

/// Completing the `@` word of a Project while an Activity is typed.
struct ProjectNameCompletionTests {
    /// Not in alphabetical order; Legacy is archived.
    let data = ProjectDirectory(projects: [("Website", false), ("Acme", false), ("Internal", false), ("Legacy", true)].map {
        ProjectValue(id: UUID(), name: $0, description: nil, colorHex: "#3B82F6", isArchived: $1)
    })

    func project(_ name: String) -> ProjectValue {
        data.projects.first { $0.name == name }!
    }

    // MARK: At the end of the text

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

    // MARK: At the cursor, marked by "|"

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
}
