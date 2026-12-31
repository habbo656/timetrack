import Foundation
import Testing
@testable import TimetrackCore

@MainActor
struct AppStoreTests {
    let app: TestApp
    var store: AppStore { app.store }

    init() throws { app = try TestApp() }

    // MARK: Saving

    @Test func attemptReportsAFailureOnceAndRunsOnFailure() {
        var restored = 0
        #expect(!store.attempt("Not saved") { throw DiskFull() } onFailure: { restored += 1 })
        #expect(app.failures == ["Not saved"])
        #expect(restored == 1)
        #expect(store.attempt("Not saved") {} onFailure: { restored += 1 })
        #expect(app.failures.count == 1)
        #expect(restored == 1)
    }

    @Test func theMenuBarShowsTheIconOnlyByDefault() {
        #expect(store.settings.menuBarDisplay == .iconOnly)
    }

    @Test func aChangedSettingIsStored() {
        store.settings.roundingGridMinutes = 5
        store.settings.menuBarDisplay = .todayTotal
        store.settings.launchesAtLogin = false
        #expect(app.book.roundingGridMinutes == 5)
        #expect(app.book.menuBarDisplay == "total")
        #expect(!app.book.launchesAtLogin)
        #expect(app.failures.isEmpty)
    }

    @Test func settingsShowTheStoredValuesAfterAFailure() {
        app.whileSavingFails {
            store.settings.gapLimitMinutes = 60
            store.summarizesWithModel.toggle()
        }
        #expect(store.settings.gapLimitMinutes == 15)
        #expect(store.summarizesWithModel == app.book.summarizesWithModel)
        #expect(app.failures.count == 2)
    }

    @Test func severalSettingsAreStoredTogetherOrNotAtAll() {
        store.settings.isReminderOn = false
        var applied: [String] = []
        store.onReminderSwitchedOn = { applied.append("reminder") }
        store.onTracksMeetingsChanged = { applied.append("meetings \(app.book.tracksMeetings)") }
        var settings = store.settings
        settings.gapLimitMinutes = 60
        settings.isReminderOn = true
        settings.tracksMeetings = true
        app.whileSavingFails { store.settings = settings }
        #expect(app.failures.count == 1)
        #expect(app.book.gapLimitMinutes == 15)
        #expect(!app.book.isReminderOn && !app.book.tracksMeetings)
        #expect(store.settings == AppSettings(app.book))
        #expect(applied.isEmpty)
        store.settings = settings
        #expect(AppSettings(app.book) == settings)
        #expect(applied == ["reminder", "meetings true"])
    }

    @Test func aProjectThatIsGoneIsNotSavedAsANewOne() throws {
        let id = try store.saveProject(nil, name: "Gone", description: "", colorHex: "#3B82F6")
        try store.deleteProject(id)
        let projects = store.data.projects
        #expect(throws: ProjectError.missing) { try store.saveProject(id, name: "Gone", description: "", colorHex: "#3B82F6") }
        app.whileSavingFails {
            #expect(throws: DiskFull.self) { try store.saveProject(app.acme, name: "Acme2", description: "", colorHex: "#3B82F6") }
        }
        #expect(store.data.projects == projects)
    }

    @Test func switchingTheReminderOnAsksForPermission() {
        var requests = 0
        store.onReminderSwitchedOn = { requests += 1 }
        store.settings.isReminderOn = false
        #expect(requests == 0)
        store.settings.isReminderOn = true
        #expect(requests == 1)
    }

    // MARK: Tracking

    @Test func startingEndsTheRunningTimeEntryAndUpdatesTheViews() {
        let revision = store.historyRevision
        store.start(description: "Plan sprint", projectID: app.website)
        #expect(app.history.suffix(2) == ["14:00–15:00 Fix login @Acme", "15:00– Plan sprint @Website"])
        #expect(store.historyRevision == revision + 1)
        store.stopTracking()
        #expect(app.book.runningTimeEntry == nil)
    }

    @Test func startingTheRunningActivityAgainChangesNothing() {
        let revision = store.historyRevision, history = app.history
        store.start(description: "Fix login", projectID: app.acme)
        #expect(app.history == history)
        #expect(store.historyRevision == revision)
    }

    @Test func trackingGoesOnWhenStoppingCannotBeSaved() {
        let revision = store.historyRevision, history = app.history
        app.whileSavingFails {
            store.stopTracking()
            store.start(description: "Plan sprint", projectID: nil)
        }
        #expect(app.history == history)
        #expect(store.historyRevision == revision)
        #expect(app.failures.count == 2)
    }

    // MARK: Undo

    private func deleteMail() throws {
        let id = try app.entry(at: 10).id
        try store.editHistory(undoName: "Delete Time Entry") { book in try book.delete(try #require(book.timeEntry(id))) }
    }

    @Test func undoTakesAnEditBack() throws {
        let history = app.history
        try deleteMail()
        #expect(app.history.count == history.count - 1)
        #expect(store.undoManager.undoActionName == "Delete Time Entry")
        store.undoManager.undo()
        #expect(app.history == history)
        #expect(!store.undoManager.canUndo)
    }

    @Test func anEditThatFailsOrChangesNothingRegistersNoUndo() throws {
        app.whileSavingFails { #expect(throws: DiskFull.self) { try deleteMail() } }
        try store.editHistory(undoName: "Nothing") { _ in }
        #expect(!store.undoManager.canUndo)
    }

    @Test func undoWaitsForTheAwayTimeDialog() async throws {
        try deleteMail()
        let history = app.history
        store.requestEdit = { false }
        store.undoManager.undo()
        #expect(app.history == history)
        #expect(await waitUntil { store.undoManager.canUndo })
        #expect(store.undoManager.undoActionName == "Delete Time Entry")
    }

    @Test func undoStaysAvailableWhenItCannotBeSaved() async throws {
        let history = app.history
        try deleteMail()
        app.whileSavingFails { store.undoManager.undo() }
        #expect(app.failures.count == 1)
        #expect(await waitUntil { store.undoManager.canUndo })
        store.undoManager.undo()
        #expect(app.history == history)
    }

    // MARK: Projects

    @Test func archivingHidesAProjectFromCompletion() throws {
        try store.setProject(app.acme, archived: true)
        #expect(store.data.projectCompletions(for: "Fix @ac").isEmpty)
        try store.setProject(app.acme, archived: false)
        #expect(store.data.projectCompletions(for: "Fix @ac").map(\.name) == ["Acme"])
    }

    // MARK: Project Summary drafts

    private var place: ProjectGroup.ID { .init(day: app.today, projectID: app.acme) }

    private var storedSummary: [String]? {
        app.model.periodReport(days: [app.today]).days[0].projects.first { $0.id == place }?.summary?.bullets
    }

    @Test func aDraftIsKeptUntilItIsSaved() throws {
        store.editSummary(place, text: "")
        #expect(!store.hasUnsavedSummaries)
        try #require(store.summaryDrafts[place]).text = "Fixed the login"
        #expect(store.hasUnsavedSummaries)
        #expect(store.unsavedSummaryNames.count == 1)
        #expect(store.unsavedSummaryNames.first?.hasPrefix("Acme · Acme Portal, ") == true)

        app.whileSavingFails { #expect(!store.saveSummaryDrafts()) }
        #expect(store.summaryDrafts[place]?.text == "Fixed the login")
        #expect(storedSummary == nil)
        #expect(app.failures.count == 1)

        #expect(store.saveSummaryDrafts())
        #expect(store.summaryDrafts.isEmpty)
        #expect(storedSummary == ["Fixed the login"])
        #expect(!store.undoManager.canUndo)
    }

    @Test func aDraftThatCannotBeSavedDoesNotKeepTheOthersFromBeingSaved() throws {
        let places = [place, .init(day: app.today, projectID: nil), .init(day: app.day(-1), projectID: app.acme)]
        for place in places {
            store.editSummary(place, text: "")
            try #require(store.summaryDrafts[place]).text = "Changed"
        }
        app.whileSavingFails { #expect(!store.saveSummaryDrafts()) }
        #expect(app.failures.count == 3)
        #expect(Set(store.summaryDrafts.keys) == Set(places))
        #expect(store.saveSummaryDrafts())
        #expect(!store.hasUnsavedSummaries)
    }

    @Test func anUnchangedDraftReplacesNothing() throws {
        store.editSummary(place, text: "Old")
        try app.book.setProjectSummary("Written since", day: app.today, project: app.book.project(app.acme), calendar: app.calendar)
        #expect(store.saveSummaryDraft(place))
        #expect(storedSummary == ["Written since"])
    }

    @Test func deletingAProjectDropsItsDrafts() throws {
        store.editSummary(.init(day: app.today, projectID: app.website), text: "Draft")
        store.editSummary(place, text: "Other")
        try store.deleteProject(app.website)
        #expect(Array(store.summaryDrafts.keys) == [place])
        #expect(store.data.project(app.website) == nil)
    }
}
