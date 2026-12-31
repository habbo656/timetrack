import AppKit
import Testing
@testable import TimetrackCore

/// Whether text typed into the Input Line comes back when it is opened again right after it was closed.
@MainActor
struct InputLineControllerTests {
    @MainActor private final class Submitted { var commands: [InputLineCommand] = [] }

    private let submitted = Submitted()
    let inputLine: InputLineController

    init() throws {
        let store = try TestApp().store, submitted = submitted
        inputLine = InputLineController(data: { store.data }, parse: store.parseInputLine, suggest: { store.suggestions(for: $0) },
                                        running: { nil }, submit: { submitted.commands.append($0) })
    }

    private func openWithTypedText() throws -> NSPanel {
        let panel = inputLine.show()
        try panel.type("Half a sent")
        return panel
    }

    @Test func escKeepsTheText() throws {
        let panel = try openWithTypedText()
        try panel.press("\u{1B}", 53)
        #expect(!panel.isVisible)
        inputLine.show()
        #expect(try panel.field().stringValue == "Half a sent")
        inputLine.close()
    }

    @Test func theShortcutKeepsTheText() throws {
        let panel = try openWithTypedText()
        inputLine.toggle()
        #expect(!panel.isVisible)
        inputLine.toggle()
        #expect(panel.isVisible)
        #expect(try panel.field().stringValue == "Half a sent")
        inputLine.close()
    }

    @Test func aGivenTextWins() throws {
        let panel = try openWithTypedText()
        inputLine.toggle()
        inputLine.show(text: "Other")
        #expect(try panel.field().stringValue == "Other")
        inputLine.close()
    }

    @Test func submittingClearsTheText() throws {
        let panel = try openWithTypedText()
        try panel.press("\r", 36)
        #expect(submitted.commands == [.start(description: "Half a sent", projectID: nil)])
        #expect(!panel.isVisible)
        inputLine.show()
        #expect(try panel.field().stringValue.isEmpty)
        inputLine.close()
    }
}
