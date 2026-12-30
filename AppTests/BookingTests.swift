import Foundation
import Testing
@testable import TimetrackCore

/// "Book Until" in the menu bar (ticket #58); its effect on tracking is tested in the core.
@MainActor
struct BookingTests {
    let app: TestApp

    init() throws { app = try TestApp() }

    var status: MenuBarStatus {
        MenuBarStatus(book: app.book, projects: app.store.data.projects, now: LaunchOptions.now, roundingGridMinutes: 15)
    }

    @Test func menuAndTooltipShowTheBooking() {
        #expect(status.bookingLine == nil)
        #expect(status.bookingTimes.count == 8)
        var refreshes = 0
        app.store.onChange = { refreshes += 1 }
        app.store.book(until: TestApp.at(16))
        #expect(refreshes == 1)
        #expect(status.running?.bookedUntil == TestApp.at(16))
        #expect(status.bookingLine == "booked until \(Format.time(TestApp.at(16)))")
        #expect(status.tooltip.contains("\nbooked until "))
        app.store.book(until: nil)
        #expect(status.bookingLine == nil)
        #expect(!status.tooltip.contains("booked"))
    }

    @Test func aFailedBookingIsReported() throws {
        try app.whileSavingFails { app.store.book(until: TestApp.at(16)) }
        #expect(app.failures.count == 1)
        #expect(status.running?.bookedUntil == nil)
    }

    @Test func aBookedMeetingIsAskedAboutWhileItRuns() throws {
        app.store.start(description: MeetingQuestion.placeholder, projectID: nil)
        app.store.book(until: TestApp.at(16))
        let question = try #require(app.book.runningTimeEntry.flatMap { MeetingQuestion($0) })
        #expect(question.details(position: 1, count: 1).contains(Format.now))
        app.store.nameMeeting(question.meeting.id, description: "Meeting: Demo", projectID: app.acme, event: nil)
        #expect(app.history.last == "15:00– Meeting: Demo @Acme")
        #expect(status.running?.bookedUntil == TestApp.at(16))
    }

    @Test func nothingIsBookedWhileIdle() {
        app.store.stopTracking()
        app.store.book(until: TestApp.at(16))
        #expect(status.running == nil)
        #expect(status.bookingLine == nil)
    }
}
