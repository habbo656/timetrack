import Foundation
import Testing
@testable import TimetrackCore

/// Planned Entries in the Report: creating, dragging, editing and taking them over. Geometry as in `TimelineTests`.
@MainActor
struct PlannedEntryTests {
    let app: TestApp
    let grid: TimelineGrid
    let editing: ReportEditing
    let dragging = TimelineDragging()
    var store: AppStore { app.store }

    init() throws {
        app = try TestApp()
        editing = ReportEditing(store: app.store)
        grid = TimelineGrid(days: [app.day(-1), app.today, app.day(1)], calendar: app.calendar, hourHeight: 40, gutterWidth: 50, width: 350)
    }

    private var plans: [PlannedEntryValue] { app.book.plannedEntries(from: app.day(-7), to: app.day(7)) }

    @discardableResult
    private func plan(_ start: Date, _ end: Date, _ description: String = "Meeting", project: UUID? = nil) throws -> PlannedEntryValue {
        try app.book.createPlannedEntry(description, project: project.flatMap(app.book.project), start: start, end: end, calendar: app.calendar)
    }

    /// Today's column is 150..<250; at `x` in it, from one time to another.
    private func drag(x: CGFloat = 200, _ from: Double, to: Double, toX: CGFloat? = nil) {
        dragging.drag(from: CGPoint(x: x, y: from * 40), to: CGPoint(x: toX ?? x, y: to * 40), grid: grid, model: app.model, editing: editing)
        dragging.release()
    }

    // MARK: Creating

    @Test func draggingIntoTheFutureCreatesAPlannedEntry() throws {
        let history = app.history
        drag(16, to: 17.5)
        let editor = try #require(editing.creating)
        #expect(editor.isPlanned)
        editor.text = "Sprint planning @Acme"
        editor.apply()
        #expect(editing.creating == nil)
        #expect(plans.map(\.interval) == [DateInterval(start: TestApp.at(16), end: TestApp.at(17, 30))])
        #expect(plans.first?.description == "Sprint planning")
        #expect(plans.first?.projectID == app.acme)
        #expect(app.history == history)
        #expect(store.undoManager.undoActionName == "New Planned Entry")
        store.undoManager.undo()
        #expect(plans.isEmpty)
    }

    @Test func theEndDecidesWhatTheEditorCreates() throws {
        #expect(editing.create(at: TestApp.at(12, 30)))
        let editor = try #require(editing.creating)
        #expect(!editor.isPlanned)
        editor.end = TestApp.at(15, 1)
        #expect(editor.isPlanned)
        editor.end = TestApp.at(13)
        #expect(!editor.isPlanned)
        editor.text = "Lunch talk"
        editor.apply()
        #expect(app.history.contains("12:30–13:00 Lunch talk"))
        #expect(plans.isEmpty)
    }

    // MARK: Editing

    @Test func aPlannedEntryIsEditedAndDeletedLikeATimeEntry() throws {
        let plan = try plan(TestApp.at(16), TestApp.at(17), project: app.legacy)
        editing.select(.planned(plan.id))
        #expect(editing.openSelection())
        let editor = try #require(editing.sheet)
        // Its archived Project stays valid.
        #expect(editor.text == "Meeting @Legacy")
        #expect(editor.canApply)
        #expect(!editor.canTakeOver)
        editor.text = "Demo @Website"
        editor.apply()
        #expect(editing.sheet == nil)
        #expect(plans.map(\.description) == ["Demo"])
        #expect(store.undoManager.undoActionName == "Edit Planned Entry")

        let delete = try #require(editing.deleteSelection)
        delete()
        #expect(plans.isEmpty)
        #expect(store.undoManager.undoActionName == "Delete Planned Entry")
        // Both edits are one step here, as they happen in one event.
        store.undoManager.undo()
        #expect(plans == [plan])
    }

    @Test func refusedTimesKeepTheEditorOpen() throws {
        editing.open(.editPlanned(try plan(TestApp.at(16), TestApp.at(17))))
        let editor = try #require(editing.sheet)
        editor.end = TestApp.at(16)
        editor.apply()
        #expect(editor.notice == "The end must be after the start.")
        editor.end = app.day(3)
        editor.apply()
        #expect(editor.notice == "A Planned Entry cannot be longer than 24 hours.")
        #expect(editing.sheet != nil)
    }

    @Test func aPlannedEntryThatIsGoneIsNamed() throws {
        let plan = try plan(TestApp.at(16), TestApp.at(17))
        editing.open(.editPlanned(plan))
        try app.book.deletePlannedEntry(plan.id)
        editing.sheet?.apply()
        #expect(editing.sheet?.notice == "This Planned Entry no longer exists.")
    }

    // MARK: Dragging

    @Test func aPlannedEntryIsMovedAcrossDaysAndResized() throws {
        let plan = try plan(TestApp.at(16), TestApp.at(17))
        drag(16.5, to: 18.5, toX: 300)
        let tomorrow = DateInterval(start: TestApp.at(18).addingTimeInterval(86400), duration: 3600)
        #expect(plans.map(\.interval) == [tomorrow])
        #expect(editing.selection == .planned(plan.id))
        store.undoManager.undo()
        #expect(plans == [plan])
        drag(16.98, to: 17.98)
        #expect(plans.first?.end == TestApp.at(18))
    }

    @Test func behindTrackedTimeItIsGrabbedAtTheRight() throws {
        try plan(TestApp.at(11), TestApp.at(11, 30))
        let history = app.history
        // On "Write report", 10:40–12:00, which lies in front.
        drag(x: 160, 11.25, to: 12.25)
        #expect(app.history != history)
        #expect(plans.first?.start == TestApp.at(11))
        store.undoManager.undo()
        #expect(app.history == history)
        drag(x: 240, 11.25, to: 12.25)
        #expect(app.history == history)
        #expect(plans.first?.start == TestApp.at(12))
    }

    @Test func itsTextIsWhereNoTrackedTimeCoversIt() {
        let block = CGRect(x: 0, y: 100, width: 100, height: 80), whole = CGRect(x: 0, y: 0, width: 100, height: 80)
        func area(_ y: CGFloat, _ height: CGFloat) -> CGRect {
            TimelineGrid.textArea(of: block, behind: [CGRect(x: 0, y: y, width: 70, height: height)])
        }
        #expect(TimelineGrid.textArea(of: block, behind: []) == whole)
        #expect(area(0, 100) == whole)
        #expect(area(140, 100) == CGRect(x: 0, y: 0, width: 100, height: 40))
        #expect(area(50, 90) == CGRect(x: 0, y: 40, width: 100, height: 40))
        #expect(area(110, 60) == CGRect(x: 70, y: 0, width: 30, height: 80))
    }

    // MARK: Taking over

    @Test func takingOverShowsThePreviewAndIsOneUndoStep() throws {
        let history = app.history, plan = try plan(TestApp.at(11), TestApp.at(11, 30))
        editing.beginTakingOver(plan.id)
        #expect(editing.takingOver == .planned(plan))
        #expect(store.takeOverChanges(.planned(plan)).map(\.activityDescription) == ["Write report"])
        #expect(app.history == history)
        editing.takeOver(.planned(plan), projectID: app.acme)
        #expect(editing.takingOver == nil)
        #expect(app.history == history[..<2] + ["10:40–11:00 Write report", "11:00–11:30 Meeting @Acme", "11:30–12:00 Write report"] + history[3...])
        #expect(plans.isEmpty)
        #expect(store.undoManager.undoActionName == "Take Over Planned Entry")
        store.undoManager.undo()
        #expect(app.history == history)
        #expect(plans == [plan])
    }

    @Test func anOngoingOneIsBooked() throws {
        let plan = try plan(TestApp.at(14, 30), TestApp.at(16))
        editing.takeOver(.planned(plan), projectID: nil)
        #expect(app.history.suffix(2) == ["14:00–14:30 Fix login @Acme", "14:30– Meeting"])
        #expect(app.book.bookedUntil == TestApp.at(16))
    }

    @Test func theEditorStoresItsChangesBeforeTakingOver() throws {
        let plan = try plan(TestApp.at(12, 30), TestApp.at(13))
        editing.open(.editPlanned(plan))
        let editor = try #require(editing.sheet)
        #expect(editor.canTakeOver)
        editor.text = "Lunch talk @Acme"
        editor.applyAndTakeOver()
        #expect(editing.sheet == nil)
        // Only once the editor's sheet has closed.
        #expect(editing.takingOver == nil)
        editing.sheetClosed()
        #expect(editing.takingOver?.title == "Lunch talk")
        #expect(editing.takingOver.flatMap(store.preselectedProjectID) == app.acme)
        editing.takingOver = nil
        editing.sheetClosed()
        #expect(editing.takingOver == nil)
    }

    @Test func aFutureOneIsNotTakenOver() throws {
        let plan = try plan(TestApp.at(15, 1), TestApp.at(16))
        editing.beginTakingOver(plan.id)
        #expect(editing.takingOver == nil)
    }

    @Test func aFailedSaveKeepsThePreviewOpen() throws {
        let history = app.history, plan = try plan(TestApp.at(11), TestApp.at(11, 30))
        editing.beginTakingOver(plan.id)
        app.whileSavingFails { editing.takeOver(.planned(plan), projectID: nil) }
        #expect(editing.takingOver != nil)
        #expect(app.history == history)
        #expect(app.failures == ["The change could not be saved."])
        #expect(!store.undoManager.canUndo)
    }

    @Test func plannedEntriesAreNotTouchedWhileAwayTimeWaits() throws {
        let plan = try plan(TestApp.at(11), TestApp.at(11, 30))
        store.requestEdit = { false }
        editing.deletePlanned(plan.id)
        editing.changeTimes(of: plan, to: DateInterval(start: TestApp.at(16), duration: 60))
        editing.beginTakingOver(plan.id)
        #expect(plans == [plan])
        #expect(editing.takingOver == nil)
    }

    @Test func oneSpanningMidnightIsShownOnBothDays() throws {
        try plan(TestApp.at(23), app.day(1).addingTimeInterval(3600))
        #expect(app.model.plans(on: app.today).map(\.end) == [app.day(1)])
        #expect(app.model.plans(on: app.day(1)).map(\.start) == [app.day(1)])
    }
}
