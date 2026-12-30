import AppKit
import Testing
@testable import TimetrackCore

/// Questions about simulated meetings, during "Fix login" @Acme, answered with the keyboard in the Input Line.
@MainActor
struct MeetingQuestionTests {
    let app: TestApp
    let inputLine: InputLineController

    init() throws {
        app = try TestApp()
        let store = app.store
        inputLine = InputLineController(data: { store.data }, parse: store.parseInputLine, suggest: { store.suggestions(for: $0) }, running: { nil },
                                        submit: { _ in })
    }

    private func ask(_ meetings: LaunchOptions.Meeting) throws -> NSPanel {
        var panel: NSPanel?
        for question in app.store.simulateMeetings(meetings) {
            panel = inputLine.ask(question, parse: app.store.parseMeeting, suggest: app.store.meetingSuggestions) { [store = app.store] command in
                guard case let .start(description, projectID) = command else { return }
                store.nameMeeting(question.meeting.id, description: description, projectID: projectID)
            }
        }
        return try #require(panel)
    }

    @Test func theTypedTextNamesTheMeeting() async throws {
        let panel = try ask(.ended)
        try await type("Kickoff @website ", in: panel)
        try await press("\r", 36, in: panel)
        #expect(app.history.contains("14:30–14:55 Meeting: Kickoff @Website"))
        #expect(app.history.last == "14:55– Fix login @Acme")
        #expect(!panel.isVisible)
    }

    @Test func severalMeetingsAreAskedOneAfterTheOther() async throws {
        let panel = try ask(.several)
        try await type("stand", in: panel)
        try await press("\u{F701}", 125, in: panel)
        try await press("\r", 36, in: panel)
        #expect(app.history.contains("14:25–14:35 Meeting: Team standup"))
        #expect(panel.isVisible)
        // Esc: later.
        try await press("\u{1B}", 53, in: panel)
        #expect(app.history.contains("14:40–14:55 Teams meeting"))
        #expect(!panel.isVisible)
    }

    @Test func aClickElsewhereKeepsTheQuestion() async throws {
        let panel = try ask(.ended)
        inputLine.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        #expect(panel.isVisible)
        inputLine.toggle()
        #expect(panel.isVisible)
        inputLine.close()
    }

    @Test func theQuestionWaitsForAnOpenInputLine() async throws {
        let panel = inputLine.show(text: "Half typed")
        _ = try ask(.ended)
        #expect(try field(in: panel).stringValue == "Half typed")
        inputLine.close()
        try await Task.sleep(for: .milliseconds(100))
        #expect(panel.isVisible)
        #expect(try field(in: panel).stringValue == "Meeting: ")
        inputLine.close()
    }

    @Test func onlyADescriptionNamesAMeeting() {
        _ = app.store.simulateMeetings(.ended)
        #expect(app.store.parseMeeting("stop") == .failure(.missingDescription))
        #expect(app.store.parseMeeting("Meeting: ") == .failure(.missingDescription))
        #expect(app.store.parseMeeting("Meeting: @Acme") == .failure(.missingDescription))
        #expect(app.store.meetingSuggestions(for: "Meeting: ").count == 2)
        #expect(!app.store.meetingSuggestions(for: "").contains { $0.description == MeetingQuestion.placeholder })
    }

    private func field(in panel: NSPanel) throws -> NSTextField {
        func find(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            return view.subviews.lazy.compactMap(find).first
        }
        panel.layoutIfNeeded()
        return try #require(panel.contentView.flatMap(find))
    }

    private func type(_ text: String, in panel: NSPanel) async throws {
        let field = try field(in: panel)
        if field.currentEditor() == nil { panel.makeFirstResponder(field) }
        let editor = try #require(field.currentEditor() as? NSTextView)
        editor.insertText(text, replacementRange: NSRange(location: (editor.string as NSString).length, length: 0))
        try await Task.sleep(for: .milliseconds(100))
    }

    private func press(_ character: String, _ keyCode: UInt16, in panel: NSPanel) async throws {
        let field = try field(in: panel)
        if field.currentEditor() == nil { panel.makeFirstResponder(field) }
        panel.sendEvent(try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
            characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: keyCode)))
        try await Task.sleep(for: .milliseconds(100))
    }
}
