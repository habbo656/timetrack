import Foundation
import Testing
@testable import TimetrackCore

/// Calendar Events in the Report and in the question about a meeting (#3). The history is `TestApp`'s; geometry as in `TimelineTests`.
@MainActor
struct CalendarEventTests {
    let app: TestApp
    let editing: ReportEditing
    var store: AppStore { app.store }

    init() async throws {
        app = try TestApp()
        editing = ReportEditing(store: app.store)
        app.calendarProvider.allEvents = [
            event("report", TestApp.at(11), TestApp.at(11, 30), series: "s"),
            event("later", TestApp.at(16), TestApp.at(17)),
        ]
        await store.calendarSync.connect()
    }

    private func event(_ title: String, _ start: Date, _ end: Date, series: String? = nil) -> CalendarEvent {
        CalendarEvent(id: "id-" + title, title: title, start: start, end: end, seriesID: series)
    }

    private func shown(_ day: Date? = nil) -> [CalendarEvent] {
        app.model.plans(on: day ?? app.today).compactMap { if case let .event(event) = $0.item { event } else { nil } }
    }

    // MARK: Report

    @Test func eventsLieInTheSecondLayerAmongPlannedEntries() throws {
        try app.book.createPlannedEntry("Plan", project: nil, start: TestApp.at(12), end: TestApp.at(13), calendar: app.calendar)
        #expect(app.model.plans(on: app.today).map(\.item.title) == ["report", "Plan", "later"])
        #expect(app.model.segments(on: app.today).count == 4)
    }

    @Test func anEventIsNeitherMovedNorResized() {
        let grid = TimelineGrid(days: [app.today], calendar: app.calendar, hourHeight: 40, gutterWidth: 50, width: 150)
        let dragging = TimelineDragging(), before = shown()
        for start in [16.5, 16.98] {
            dragging.drag(from: CGPoint(x: 100, y: start * 40), to: CGPoint(x: 100, y: 18 * 40), grid: grid, model: app.model, editing: editing)
            #expect(dragging.interval == nil)
            dragging.release()
        }
        #expect(shown() == before)
        #expect(editing.creating == nil)
    }

    @Test func takingOverIsOneUndoStepAndRemembersTheProjectOfASeries() throws {
        let history = app.history, event = try #require(shown().first)
        editing.beginTakingOver(event)
        #expect(editing.takingOver == .event(event))
        #expect(store.takeOverChanges(.event(event)).map(\.activityDescription) == ["Write report"])
        #expect(store.preselectedProjectID(for: .event(event)) == nil)
        editing.takeOver(.event(event), projectID: app.acme)
        #expect(editing.takingOver == nil)
        #expect(app.history.contains("11:00–11:30 report @Acme"))
        #expect(shown().map(\.title) == ["later"])
        #expect(store.preselectedProjectID(for: .event(self.event("next", TestApp.at(9), TestApp.at(10), series: "s"))) == app.acme)
        #expect(store.undoManager.undoActionName == "Take Over Event")
        store.undoManager.undo()
        #expect(app.history == history)
        #expect(shown().count == 2)
    }

    @Test func theReturnKeyTakesOverAndTheDeleteKeyHides() throws {
        let events = shown()
        editing.select(.event(events[0].id))
        #expect(editing.openSelection())
        #expect(editing.takingOver == .event(events[0]))
        editing.takingOver = nil
        // Not before its start.
        editing.select(.event(events[1].id))
        #expect(editing.openSelection())
        #expect(editing.takingOver == nil)
        let hide = try #require(editing.deleteSelection)
        hide()
        #expect(shown() == [events[0]])
        #expect(store.undoManager.undoActionName == "Hide Event")
        store.undoManager.undo()
        #expect(shown() == events)
    }

    @Test func eventsAreNotTouchedWhileAwayTimeWaits() throws {
        let events = shown()
        store.requestEdit = { false }
        editing.beginTakingOver(events[0])
        editing.hide(events[0])
        #expect(editing.takingOver == nil)
        #expect(shown() == events)
    }

    @Test func aRefreshUpdatesTheReportAndAFailureKeepsTheEvents() {
        let revision = store.historyRevision
        app.calendarProvider.allEvents.removeLast()
        store.calendarSync.refresh()
        #expect(store.historyRevision > revision)
        #expect(shown().map(\.title) == ["report"])
        app.calendarProvider.state = .denied
        store.calendarSync.refresh()
        #expect(shown().map(\.title) == ["report"])
        #expect(store.calendarSync.problem == .denied)
    }

    @Test func disconnectingRemovesTheEvents() {
        app.whileSavingFails { store.disconnectCalendar() }
        #expect(app.failures.count == 1)
        #expect(shown().count == 2)
        store.disconnectCalendar()
        #expect(shown().isEmpty)
        #expect(!store.calendarSync.isConnected)
    }

    /// Ticket #157.
    @Test func turningOffShowCalendarEventsChangesOnlyTheTimeline() throws {
        try app.book.createPlannedEntry("Plan", project: nil, start: TestApp.at(12), end: TestApp.at(13), calendar: app.calendar)
        editing.hide(try #require(shown().first))
        store.settings.showsCalendarEvents = false
        #expect(app.model.plans(on: app.today).map(\.item.title) == ["Plan"])
        #expect(!app.book.showsCalendarEvents)
        #expect(store.calendarSync.isConnected)
        let meeting = try app.entry(at: 10, 40)
        app.calendarProvider.allEvents.append(event("Daily", TestApp.at(10, 40), TestApp.at(12)))
        store.calendarSync.refresh()
        #expect(store.meetingEvents(during: meeting).map(\.title) == ["Daily"])
        store.settings.showsCalendarEvents = true
        // The one hidden by itself stays hidden.
        #expect(shown().map(\.title) == ["Daily", "later"])
    }

    // MARK: Meetings

    /// The question about a meeting 14:30–14:55, tracked during "Fix login" @Acme.
    private func ask(_ events: CalendarEvent...) async throws -> (model: InputLineModel, meeting: TimeEntryValue) {
        app.calendarProvider.allEvents = events
        store.calendarSync.refresh()
        let question = try #require(store.simulateMeetings(.ended).first)
        let store = store, meeting = question.meeting
        let model = InputLineModel(data: store.data, running: nil, question: question, events: store.meetingEvents(during: meeting),
                                   text: MeetingQuestion.prefix, parse: store.parseMeeting, suggest: store.meetingSuggestions, submit: { _ in }, close: {})
        return (model, meeting)
    }

    /// What Enter does.
    private func answer(_ model: InputLineModel, _ meeting: TimeEntryValue) throws {
        guard case let .success(.start(description, projectID)) = store.parseMeeting(model.text) else { throw CalendarError.denied }
        store.nameMeeting(meeting.id, description: description, projectID: projectID, event: model.event(named: description))
    }

    @Test func theOnlyFittingEventIsFilledInWithTheProjectOfItsSeries() async throws {
        try app.book.takeOver(event("yesterday", app.day(-1), app.day(-1) + 3600, series: "daily"), project: app.book.project(app.website))
        let (model, meeting) = try await ask(event("Daily", TestApp.at(14, 30), TestApp.at(15), series: "daily"),
                                             event("later", TestApp.at(16), TestApp.at(17)))
        #expect(model.text == "Daily @Website ")
        #expect(model.notice == nil)
        #expect(!model.isCompleting)
        try answer(model, meeting)
        #expect(app.history.contains("14:30–14:55 Daily @Website"))
        #expect(shown().map(\.title) == ["later"])
        // One step, the event included.
        store.undoManager.undo()
        #expect(shown().map(\.title).contains("Daily"))
    }

    @Test func amongSeveralFittingEventsTheUserChooses() async throws {
        let (model, meeting) = try await ask(event("Daily", TestApp.at(14, 30), TestApp.at(15)), event("Sync @home", TestApp.at(14, 15), TestApp.at(15)))
        #expect(model.text == MeetingQuestion.prefix)
        let titles = model.rows.prefix(2).map { if case let .event(event) = $0 { event.title } else { "" } }
        // Without the "@", which would name a Project.
        #expect(titles == ["Daily", "Sync home"])
        model.moveSelection(by: 1)
        model.moveSelection(by: 1)
        model.confirm()
        #expect(model.text == "Sync home")
        #expect(model.selection == nil)
        // Its Project can be added.
        model.text += " @Acme"
        try answer(model, meeting)
        #expect(app.history.contains("14:30–14:55 Sync home @Acme"))
        #expect(shown().map(\.title) == ["Daily"])
    }

    @Test func aShortCallDuringALongEventIsNotNamedAfterItByItself() async throws {
        let (model, _) = try await ask(event("Focus time", TestApp.at(12), TestApp.at(15)))
        #expect(model.text == MeetingQuestion.prefix)
        guard case .event = try #require(model.rows.first) else { Issue.record("The event is offered"); return }
    }

    @Test func theAnswerDecidesWhichEventItWas() async throws {
        let (model, _) = try await ask(event("Review", TestApp.at(14, 30), TestApp.at(15)), event("Review Q1", TestApp.at(14, 15), TestApp.at(15)))
        model.choose(model.rows[0])
        #expect(model.text == "Review")
        #expect(model.event(named: "Review")?.title == "Review")
        #expect(model.event(named: "Review with Kim")?.title == "Review")
        #expect(model.event(named: "Review Q1")?.title == "Review Q1")
        #expect(model.event(named: "Reviewing invoices") == nil)
    }

    @Test func anotherAnswerLeavesTheEvent() async throws {
        let (model, meeting) = try await ask(event("Daily", TestApp.at(14, 30), TestApp.at(15)))
        #expect(model.text == "Daily")
        model.text = "Phone call"
        try answer(model, meeting)
        #expect(app.history.contains("14:30–14:55 Phone call"))
        #expect(shown().map(\.title) == ["Daily"])
    }

    @Test func withoutAFittingEventTheQuestionIsAsBefore() async throws {
        let (model, _) = try await ask(event("later", TestApp.at(16), TestApp.at(17)))
        #expect(model.text == MeetingQuestion.prefix)
        guard case .interrupted = try #require(model.rows.first) else { Issue.record("The interrupted Activity comes first"); return }
    }
}
