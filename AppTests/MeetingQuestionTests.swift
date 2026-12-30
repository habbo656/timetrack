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
            panel = inputLine.ask(question, parse: app.store.parseMeeting, suggest: app.store.meetingSuggestions,
                                  assign: { [store = app.store] in store.assignMeeting(question.meeting.id, to: $0) }) { [store = app.store] command, event in
                guard case let .start(description, projectID) = command else { return }
                store.nameMeeting(question.meeting.id, description: description, projectID: projectID, event: event)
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

    @Test func theFirstRowMakesTheMeetingPartOfTheInterruptedActivity() async throws {
        let before = app.history
        let panel = try ask(.ended)
        try await press("\u{F701}", 125, in: panel)
        try await press("\r", 36, in: panel)
        #expect(!panel.isVisible)
        #expect(app.history.last == before.last)
        #expect(app.store.undoManager.undoActionName == "Assign Meeting")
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

    // MARK: Calls

    @Test func aCallIsTrackedAndAskedAboutUnlessNamedByHand() throws {
        var isInCall: Bool? = false, questions = 0
        app.book.onMeetingEnded = { if MeetingQuestion($0, interrupted: $1) != nil { questions += 1 } }
        let monitor = CallMonitor(isMicrophoneInUse: { isInCall }) { [store = app.store] event in store.handleSystemEvent(event) }
        func poll(_ hour: Int, _ minute: Int) {
            app.clock.now = TestApp.at(hour, minute)
            monitor.poll()
        }
        isInCall = true
        poll(15, 0)
        poll(15, 1)
        // Core Audio does not answer: the call goes on.
        isInCall = nil
        poll(15, 10)
        #expect(app.history.last == "15:00– Teams meeting")
        isInCall = false
        poll(15, 30)
        #expect(app.history.suffix(2) == ["15:00–15:30 Teams meeting", "15:30– Fix login @Acme"])
        #expect(questions == 1)

        isInCall = true
        poll(15, 40)
        poll(15, 41)
        app.store.nameMeeting(try #require(app.book.runningTimeEntry).id, description: "Meeting: Kickoff", projectID: nil, event: nil)
        isInCall = false
        poll(15, 50)
        #expect(app.history.contains("15:40–15:50 Meeting: Kickoff"))
        #expect(questions == 1)
    }

    @Test func switchingTheSettingOffEndsTheMeeting() {
        let monitor = CallMonitor(isMicrophoneInUse: { true }) { [store = app.store] event in store.handleSystemEvent(event) }
        monitor.setRunning(true)
        app.clock.now = TestApp.at(15, 1)
        monitor.poll()
        app.clock.now = TestApp.at(15, 20)
        monitor.setRunning(false)
        #expect(app.history.suffix(2) == ["15:00–15:20 Teams meeting", "15:20– Fix login @Acme"])
    }

    @Test func theSettingIsStoredAndReported() {
        var changes = 0
        app.store.onTracksMeetingsChanged = { changes += 1 }
        app.store.settings.tracksMeetings = true
        #expect(app.book.tracksMeetings)
        #expect(changes == 1)
        app.whileSavingFails { app.store.settings.tracksMeetings = false }
        #expect(app.store.settings.tracksMeetings)
        #expect(changes == 1)
    }

    @Test func coreAudioAnswersWithoutPermission() {
        #expect(TeamsMicrophone.isInUse() != nil)
    }
}
