import Foundation
import Testing
@testable import TimetrackCore
import TimetrackMockData

/// The dialog after the screen was locked from 14:30 to 15:00.
@MainActor
struct AwayTimeModelTests {
    let app: TestApp
    let away: AwayTime

    init() throws {
        app = try TestApp()
        let app = app
        app.store.handleSystemEvent { book in
            app.clock.now = TestApp.at(14, 30)
            book.screenLocked()
            app.clock.now = LaunchOptions.now
            book.screenUnlocked()
        }
        away = try #require(app.book.pendingAwayTime)
    }

    private func dialog(_ choice: AwayTimeModel.Choice, text: String = "") -> AwayTimeModel {
        AwayTimeModel(store: app.store, awayTime: away, choice: choice, newActivityText: text) { [app] assignment, thenTracking in
            _ = app.store.resolveAwayTime(assignment, thenTracking: thenTracking)
        }
    }

    @Test func theLastActivityGetsTheAwayTime() {
        let dialog = dialog(.lastActivity)
        #expect(dialog.nextActivityDescription == "Fix login")
        dialog.apply()
        #expect(app.history.last == "14:00– Fix login @Acme")
        #expect(app.book.pendingAwayTime == nil)
    }

    @Test func aNewActivityGetsTheAwayTime() {
        let dialog = dialog(.newActivity, text: "Phone call @website")
        dialog.keepsTracking = false
        #expect(dialog.nextActivityDescription == "Phone call")
        dialog.apply()
        #expect(app.history.suffix(2) == ["14:00–14:30 Fix login @Acme", "14:30–15:00 Phone call @Website"])
    }

    @Test func anExistingActivityGetsTheAwayTime() throws {
        let dialog = dialog(.existingActivity)
        #expect(dialog.existingActivityID == dialog.existingActivities.first?.id)
        dialog.existingActivityID = try #require(dialog.existingActivities.first { $0.descriptionText == "Read mail" }).id
        dialog.apply()
        #expect(app.history.last == "14:30– Read mail")
    }

    @Test func discardingTracksOnFromTheReturn() {
        dialog(.discard).apply()
        #expect(app.history.suffix(2) == ["14:00–14:30 Fix login @Acme", "15:00– Fix login @Acme"])
    }

    @Test func anIncompleteChoiceCannotBeApplied() {
        let dialog = dialog(.newActivity)
        for text in ["", "@Acme", "stop", "Call @Nobody", "Call @Legacy"] {
            dialog.newActivityText = text
            #expect(dialog.assignment == nil, "\(text)")
            #expect(dialog.nextActivityDescription == nil, "\(text)")
        }
        #expect(dialog.newActivityNotice?.contains("@Legacy") == true)
        dialog.apply()
        #expect(app.book.pendingAwayTime != nil)
        dialog.choice = .discard
        #expect(dialog.newActivityNotice == nil)
    }

    @Test func theQuestionStaysWhenTheAnswerCannotBeSaved() {
        let history = app.history
        app.whileSavingFails { dialog(.lastActivity).apply() }
        #expect(app.book.pendingAwayTime == away)
        #expect(app.history == history)
        #expect(app.failures.count == 1)
    }

    @Test func activitiesOfArchivedProjectsAreNotOffered() throws {
        try app.store.setProject(app.acme, archived: true)
        #expect(Set(dialog(.existingActivity).existingActivities.map(\.descriptionText)) == ["Read mail", "Write report"])
    }
}
