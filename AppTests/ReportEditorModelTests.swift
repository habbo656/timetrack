import Foundation
import Testing
@testable import TimetrackCore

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

    // MARK: The popup for a new entry

    /// The popup at 12:00–13:00, which answers the question with `discards` and counts it.
    private func popup(typing text: String, discards: Bool = false) -> (editor: Editor, questions: () -> [String]) {
        let editor = Editor(.create(DateInterval(start: TestApp.at(12), end: TestApp.at(13))), app)
        var questions: [String] = []
        editor.model.confirmsDiscarding = { question, info in
            questions.append("\(question) \(info)")
            // The question closes the popup.
            editor.model.popupClosed(byEsc: false)
            return discards
        }
        editor.model.text = text
        return (editor, { questions })
    }

    @Test func cancellingTheQuestionKeepsTheTypedActivityAndTimes() {
        let (editor, questions) = popup(typing: "Lunch talk")
        editor.model.end = TestApp.at(12, 30)
        #expect(!editor.model.mayDiscard())
        #expect(questions() == ["Discard the new Time Entry? “Lunch talk” has not been saved."])
        #expect(!editor.isClosed)
        #expect(editor.model.isPopupOpen)
        #expect(editor.model.text == "Lunch talk")
        #expect(editor.model.end == TestApp.at(12, 30))
    }

    @Test func theQuestionNamesAPlannedEntryAndAllowsDiscardingIt() {
        let (editor, questions) = popup(typing: "Lunch talk", discards: true)
        editor.model.end = app.day(1)
        #expect(editor.model.mayDiscard())
        #expect(questions() == ["Discard the new Planned Entry? “Lunch talk” has not been saved."])
    }

    @Test(arguments: ["", " \n"]) func withoutATypedActivityThePopupClosesWithoutAQuestion(text: String) {
        let (editor, questions) = popup(typing: text)
        editor.model.end = TestApp.at(12, 30)
        #expect(editor.model.mayDiscard())
        #expect(!editor.isClosed)
        editor.model.popupClosed(byEsc: false)
        #expect(editor.isClosed)
        #expect(questions().isEmpty)
    }

    @Test func escClosesThePopupWithoutAQuestion() {
        let (editor, questions) = popup(typing: "Lunch talk")
        editor.model.popupClosed(byEsc: true)
        #expect(editor.isClosed)
        #expect(questions().isEmpty)
    }

    @Test func turningToAnotherWindowKeepsTheTypedActivity() {
        let (editor, questions) = popup(typing: "Lunch talk")
        editor.model.popupClosed(byEsc: false)
        #expect(!editor.isClosed)
        #expect(!editor.model.isPopupOpen)
        editor.model.reopenPopup()
        #expect(editor.model.isPopupOpen)
        #expect(editor.model.text == "Lunch talk")
        #expect(questions().isEmpty)
    }

    /// macOS does not quit while a sheet is open.
    @Test func sheetsAreNotAskedAbout() throws {
        let editor = Editor(.edit(try app.entry(at: 10)), app)
        editor.model.text = "Answer mail"
        #expect(!editor.model.hasUnsavedText)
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
        let mail = ActivityValue(try #require(app.book.timeEntry(try app.entry(at: 10).id)?.activity))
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
