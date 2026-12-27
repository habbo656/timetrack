import Foundation
import Testing
@testable import TimetrackCore
import TimetrackMockData

@MainActor
struct InputLineModelTests {
    let app: TestApp

    init() throws { app = try TestApp() }

    @MainActor
    private final class Line {
        private(set) var submitted: [InputLineCommand] = []
        private(set) var isClosed = false
        private(set) var model: InputLineModel!

        init(_ app: TestApp, text: String = "") {
            model = InputLineModel(data: app.store.data, running: nil, text: text, parse: app.store.parseInputLine,
                                   suggest: app.store.suggestions, submit: { [unowned self] in submitted.append($0) },
                                   close: { [unowned self] in isClosed = true })
        }
    }

    @Test func enterSubmitsTheTypedText() {
        let line = Line(app, text: "Plan  sprint @website")
        line.model.confirm()
        line.model.text = "stop"
        line.model.confirm()
        #expect(line.submitted == [.start(description: "Plan sprint", projectID: app.website), .stop])
    }

    @Test func anEmptyLineDoesNothing() {
        let line = Line(app)
        line.model.confirm()
        #expect(line.submitted.isEmpty)
        #expect(line.model.notice == nil)
    }

    @Test func aMissingDescriptionIsNamedOnlyAfterEnter() {
        let line = Line(app, text: "@Acme")
        #expect(line.model.notice == nil)
        line.model.confirm()
        #expect(line.submitted.isEmpty)
        #expect(line.model.notice == "Type a description for the Activity.")
        line.model.text = "@Acme "
        #expect(line.model.notice == nil)
    }

    @Test func anUnknownProjectIsNamedOnceNothingCompletesIt() {
        let line = Line(app, text: "Fix @We")
        #expect(line.model.notice == nil)
        line.model.text = "Fix @Wex"
        #expect(line.model.notice?.contains("@Wex") == true)
        line.model.confirm()
        #expect(line.submitted.isEmpty)
        line.model.text = "Fix @Legacy"
        #expect(line.model.notice?.contains("@Legacy") == true)
        line.model.text = "Fix @Acme @Website"
        #expect(line.model.notice == "Use only one @Project.")
    }

    @Test func enterAndTabCompleteTheProject() {
        let line = Line(app, text: "Fix @w")
        #expect(line.model.selection == 0)
        line.model.confirm()
        #expect(line.model.text == "Fix @Website ")
        #expect(line.model.selection == nil)
        #expect(line.submitted.isEmpty)
        line.model.text = "Fix @a"
        line.model.complete()
        #expect(line.model.text == "Fix @Acme ")
        // Without an "@" word there is nothing to complete.
        line.model.complete()
        #expect(line.model.text == "Fix @Acme ")
    }

    @Test func arrowKeysSelectASuggestion() throws {
        let line = Line(app, text: "login")
        #expect(line.model.rows.count == 1)
        #expect(line.model.selection == nil)
        line.model.moveSelection(by: -1)
        #expect(line.model.selection == nil)
        line.model.moveSelection(by: 1)
        line.model.moveSelection(by: 1)
        #expect(line.model.selection == 0)
        line.model.confirm()
        #expect(line.submitted == [.start(description: "Fix login", projectID: app.acme)])
        line.model.moveSelection(by: -1)
        #expect(line.model.selection == nil)
        line.model.moveSelection(by: 1)
        line.model.text = "log"
        #expect(line.model.selection == nil)
    }

    @Test func escCloses() {
        let line = Line(app, text: "Fix")
        line.model.cancel()
        #expect(line.isClosed)
        #expect(line.submitted.isEmpty)
    }
}
