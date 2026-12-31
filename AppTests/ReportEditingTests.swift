import Foundation
import Testing
@testable import TimetrackCore

@MainActor
struct ReportEditingTests {
    let app: TestApp
    let editing: ReportEditing
    var store: AppStore { app.store }

    init() throws {
        app = try TestApp()
        editing = ReportEditing(store: app.store)
    }

    @Test func deletingCanBeUndone() throws {
        let history = app.history
        editing.select(.timeEntry(try app.entry(at: 10).id, day: app.today))
        let delete = try #require(editing.deleteSelection)
        delete()
        #expect(app.history == history.filter { !$0.contains("Read mail") })
        #expect(store.undoManager.undoActionName == "Delete Time Entry")
        store.undoManager.undo()
        #expect(app.history == history)
    }

    @Test func mergingAdjacentTimeEntries() throws {
        editing.merge(try app.entry(at: 9), with: try app.entry(at: 10).id)
        #expect(app.history.first == "9:00–10:30 Fix login @Acme")
        #expect(store.undoManager.undoActionName == "Merge Time Entries")
    }

    @Test func unchangedTimesAreNoEdit() throws {
        let entry = try app.entry(at: 9)
        editing.changeTimes(of: entry, to: DateInterval(start: entry.start, end: try #require(entry.end)))
        #expect(!store.undoManager.canUndo)
    }

    @Test func aFailedSaveIsReportedAndChangesNothing() throws {
        let history = app.history, entry = try app.entry(at: 9)
        app.whileSavingFails { editing.delete(entry.id, on: app.today) }
        #expect(app.history == history)
        #expect(app.failures == ["The change could not be saved."])
        #expect(!store.undoManager.canUndo)
    }

    @Test func everyEditIsRefusedWhileAwayTimeWaits() throws {
        let history = app.history, entry = try app.entry(at: 10)
        store.requestEdit = { false }
        editing.delete(entry.id, on: app.today)
        editing.open(.edit(entry))
        editing.previewGaps(days: [app.today])
        editing.newDayOff(on: app.today)
        #expect(app.history == history)
        #expect(editing.sheet == nil)
        #expect(editing.fillingGaps == nil)
        #expect(editing.daysOffEdit == nil)
    }

    @Test func editorsOpenAsSheetOrPopup() throws {
        #expect(!editing.create(at: TestApp.at(9, 30)))
        #expect(editing.creating == nil)
        #expect(editing.create(at: TestApp.at(16)))
        #expect(editing.creating?.isPlanned == true)
        editing.creating?.close()
        #expect(editing.create(at: TestApp.at(12, 50)))
        #expect(editing.creating?.start == TestApp.at(12, 45))
        editing.creating?.close()
        #expect(editing.creating == nil)

        editing.select(.timeEntry(try app.entry(at: 10).id, day: app.today))
        #expect(editing.openSelection())
        #expect(editing.sheet?.text == "Read mail")
    }

    @Test func thePreviewOfFilledGapsStaysOpenWhenSavingFails() throws {
        editing.previewGaps(days: [app.today])
        let request = try #require(editing.fillingGaps)
        app.whileSavingFails { editing.fillGaps(request) }
        #expect(editing.fillingGaps != nil)
        #expect(app.failures.count == 1)
        let history = app.history
        editing.fillGaps(request)
        #expect(editing.fillingGaps == nil)
        #expect(app.history != history)
        store.undoManager.undo()
        #expect(app.history == history)
    }

    // MARK: Selection

    @Test func draggingBackwardsSelectsTheDaysInOrder() {
        editing.selectDays(from: app.day(1), to: app.day(-1))
        #expect(editing.selection == .days(app.day(-1)...app.day(1)))
        #expect(editing.isSelected(app.today))
        #expect(!editing.isSelected(app.day(2)))
        #expect(editing.deleteSelection == nil)
        editing.deselect()
        #expect(!editing.openSelection())
    }

    // MARK: Days Off

    private var daysOff: [ClosedRange<Date>] {
        app.book.daysOff(calendar: app.calendar).map { $0.first...$0.last }
    }

    @Test func aDayOffIsEnteredForTheSelectedDays() throws {
        editing.selectDays(from: app.day(5), to: app.day(7))
        editing.newDayOff(on: app.day(6))
        let edit = try #require(editing.daysOffEdit)
        #expect(edit.first == app.day(5) && edit.last == app.day(7))
        app.whileSavingFails { #expect(editing.save(edit, first: edit.first, last: edit.last) == nil) }
        #expect(editing.daysOffEdit != nil)
        #expect(daysOff.isEmpty)
        #expect(app.failures.count == 1)

        #expect(editing.save(edit, first: edit.first, last: edit.last) == nil)
        #expect(editing.daysOffEdit == nil)
        #expect(daysOff == [app.day(5)...app.day(7)])
        #expect(store.undoManager.undoActionName == "New Day Off")
        store.undoManager.undo()
        #expect(daysOff.isEmpty)
    }

    @Test func outsideTheSelectionADayOffIsForThatDay() {
        editing.selectDays(from: app.day(5), to: app.day(7))
        editing.newDayOff(on: app.day(9))
        #expect(editing.daysOffEdit?.first == app.day(9))
        #expect(editing.daysOffEdit?.last == app.day(9))
    }

    @Test func refusedDaysOffKeepTheDialogOpenWithANotice() throws {
        editing.newDayOff(on: app.today)
        let edit = try #require(editing.daysOffEdit)
        #expect(editing.save(edit, first: .distantPast, last: app.today) != nil)
        #expect(editing.daysOffEdit != nil)
        #expect(daysOff.isEmpty)
        #expect(app.failures.isEmpty)
    }

    @Test func deletingDaysOffDeselectsThem() throws {
        try app.book.addDaysOff(from: app.day(5), to: app.day(7), calendar: app.calendar)
        let id = try #require(app.book.daysOff(calendar: app.calendar).first).id
        editing.select(.daysOff(id))
        let delete = try #require(editing.deleteSelection)
        app.whileSavingFails { delete() }
        #expect(daysOff.count == 1)
        #expect(editing.selection == .daysOff(id))
        #expect(app.failures.count == 1)
        delete()
        #expect(daysOff.isEmpty)
        #expect(editing.selection == nil)
    }

    // MARK: Project Summaries

    @Test func replacingAnEditedProjectSummaryIsAskedAboutFirst() async throws {
        try app.book.setProjectSummary("Mine", day: app.today, project: app.book.project(app.acme), calendar: app.calendar)
        func summary() -> ProjectSummary? {
            app.model.periodReport(days: [app.today]).days[0].projects.first { $0.project?.id == app.acme }?.summary
        }
        let place = ReportEditing.SummaryPlace(day: app.today, project: store.data.project(app.acme))
        editing.regenerateSummary(summary(), at: place)
        #expect(editing.regenerating != nil)
        #expect(summary()?.bullets == ["Mine"])
        editing.regenerate(place)
        #expect(await waitUntil { summary()?.bullets == ["Simulated summary"] })
    }

    @Test func theStoreKnowsThePopupForANewEntryWhileItIsOpen() throws {
        editing.open(.create(DateInterval(start: TestApp.at(12), end: TestApp.at(13))))
        let popup = try #require(app.store.newEntry)
        #expect(popup === editing.creating)
        popup.close()
        #expect(app.store.newEntry == nil)
    }
}
