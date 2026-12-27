import Foundation
import Testing
@testable import TimetrackCore
import TimetrackMockData

@MainActor
struct ReportEditorModelTests {
    let app: TestApp

    init() throws { app = try TestApp() }

    @MainActor
    private final class Editor {
        let model: ReportEditorModel
        private(set) var isClosed = false

        init(_ kind: ReportEditorModel.Kind, _ app: TestApp) {
            var close: () -> Void = {}
            model = ReportEditorModel(kind: kind, store: app.store) { close() }
            close = { [unowned self] in isClosed = true }
        }
    }

    @Test func anAppliedEditClosesTheEditorAndCanBeUndone() throws {
        let editor = Editor(.edit(try app.entry(at: 10)), app)
        #expect(editor.model.text == "Read mail")
        editor.model.text = "Answer mail @website"
        editor.model.end = TestApp.at(10, 20)
        editor.model.apply()
        #expect(editor.isClosed)
        #expect(app.history[1] == "10:00–10:20 Answer mail @Website")
        #expect(app.store.undoManager.undoActionName == "Edit Time Entry")
    }

    @Test func anOverlapKeepsTheEditorOpenUntilItIsCorrected() throws {
        let history = app.history
        let editor = Editor(.edit(try app.entry(at: 10)), app)
        editor.model.end = TestApp.at(11)
        editor.model.apply()
        #expect(!editor.isClosed)
        #expect(editor.model.notice?.contains("Write report") == true)
        #expect(app.history == history)
        #expect(!app.store.undoManager.canUndo)

        // A text field writes back unchanged text.
        editor.model.text = editor.model.text
        #expect(editor.model.notice != nil)
        editor.model.end = TestApp.at(10, 40)
        #expect(editor.model.notice == nil)
        editor.model.apply()
        #expect(editor.isClosed)
    }

    @Test func aFailedSaveKeepsTheEditorOpen() throws {
        let history = app.history
        let editor = Editor(.create(DateInterval(start: TestApp.at(12), end: TestApp.at(13))), app)
        editor.model.text = "Lunch talk"
        app.whileSavingFails { editor.model.apply() }
        #expect(!editor.isClosed)
        #expect(editor.model.notice == "The change could not be saved.")
        #expect(editor.model.text == "Lunch talk")
        #expect(app.history == history)
        editor.model.apply()
        #expect(editor.isClosed)
        #expect(app.history.contains("12:00–13:00 Lunch talk"))
    }

    @Test func nothingIsAppliedWhileAwayTimeWaits() throws {
        let history = app.history
        let editor = Editor(.split(try app.entry(at: 9)), app)
        app.store.requestEdit = { false }
        editor.model.apply()
        #expect(!editor.isClosed)
        #expect(app.history == history)
        app.store.requestEdit = { true }
        editor.model.apply()
        #expect(editor.isClosed)
        #expect(app.history.prefix(2) == ["9:00–9:30 Fix login @Acme", "9:30–10:00 Fix login @Acme"])
    }

    @Test func anUnknownProjectCannotBeApplied() throws {
        let editor = Editor(.edit(try app.entry(at: 10)), app)
        editor.model.text = "Read mail @Nobody"
        #expect(!editor.model.canApply)
        #expect(editor.model.notice?.contains("@Nobody") == true)
        editor.model.text = "Read mail @Legacy"
        #expect(!editor.model.canApply)
    }

    @Test func anArchivedProjectStaysValidForItsActivity() throws {
        let acme = try #require(app.book.project(app.acme))
        try app.book.archive(acme)
        let editor = Editor(.edit(try app.entry(at: 9)), app)
        #expect(editor.model.text == "Fix login @Acme")
        #expect(editor.model.canApply)
    }

    @Test func aTimeEntryDeletedMeanwhileIsNamed() throws {
        let entry = try app.entry(at: 10)
        let editor = Editor(.edit(entry), app)
        try app.book.delete(try #require(app.book.timeEntry(entry.id)))
        editor.model.apply()
        #expect(!editor.isClosed)
        #expect(editor.model.notice == "This Time Entry no longer exists.")
    }

    @Test func mergingActivitiesIsAskedAboutFirst() throws {
        let mail = MockActivity(try #require(app.book.timeEntry(try app.entry(at: 10).id)?.activity))
        let editor = Editor(.changeActivity(mail), app)
        editor.model.text = "Fix login @Acme"
        editor.model.apply()
        #expect(!editor.isClosed)
        #expect(editor.model.collision?.description == "Fix login")
        #expect(app.history[1] == "10:00–10:30 Read mail")
        editor.model.apply(merging: true)
        #expect(editor.isClosed)
        #expect(app.history[1] == "10:00–10:30 Fix login @Acme")
        #expect(app.store.undoManager.undoActionName == "Merge Activities")
    }

    @Test func timesAreTakenOverFromTheNeighbours() throws {
        let editor = Editor(.edit(try app.entry(at: 10, 40)), app)
        #expect(editor.model.previousEnd?.activity == "Read mail")
        #expect(editor.model.canSetStartToPrevious)
        editor.model.setStartToPrevious()
        editor.model.setEndToNext()
        #expect(editor.model.start == TestApp.at(10, 30))
        #expect(editor.model.end == TestApp.at(14))
        #expect(!editor.model.canSetStartToPrevious)
        #expect(!editor.model.canSetEndToNext)
    }

    @Test func theRunningTimeEntryHasNoEndToSet() throws {
        let editor = Editor(.edit(try app.entry(at: 14)), app)
        #expect(editor.model.isRunning)
        #expect(editor.model.nextStart == nil)
        editor.model.start = TestApp.at(13, 30)
        editor.model.apply()
        #expect(app.history.last == "13:30– Fix login @Acme")
    }
}
