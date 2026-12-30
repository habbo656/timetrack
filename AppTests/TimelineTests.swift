import Foundation
import Testing
@testable import TimetrackCore

/// The Timeline's geometry and drags: three Days of 100 points beside a gutter of 50, 40 points an hour.
@MainActor
struct TimelineTests {
    let app: TestApp
    let grid: TimelineGrid
    let editing: ReportEditing
    let dragging = TimelineDragging()

    init() throws {
        app = try TestApp()
        editing = ReportEditing(store: app.store)
        grid = TimelineGrid(days: [app.day(-1), app.today, app.day(1)], calendar: app.calendar, hourHeight: 40, gutterWidth: 50, width: 350)
    }

    // MARK: Points and times

    @Test func pointsHaveADay() {
        #expect(grid.day(at: CGPoint(x: 49, y: 0)) == nil)
        #expect(grid.day(at: CGPoint(x: 50, y: 0)) == app.day(-1))
        #expect(grid.day(at: CGPoint(x: 150, y: 0)) == app.today)
        #expect(grid.nearestDay(to: CGPoint(x: -500, y: 0)) == app.day(-1))
        #expect(grid.nearestDay(to: CGPoint(x: 5000, y: 0)) == app.day(1))
    }

    @Test func pointsHaveATime() {
        #expect(grid.offset(of: TestApp.at(9, 30), on: app.today) == 380)
        #expect(grid.moments(at: 380, on: app.today) == [TestApp.at(9, 30)])
        #expect(grid.moment(at: 380, on: app.today, sameSideAs: app.today) == TestApp.at(9, 30))
    }

    @Test func clockHoursStayInPlaceOnTheDayTheClocksChange() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 29)))
        let noon = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 12)))
        let grid = TimelineGrid(days: [day], calendar: calendar, hourHeight: 40, gutterWidth: 50, width: 150)
        #expect(grid.offset(of: noon, on: day) == 480)
        #expect(grid.moments(at: 480, on: day) == [noon])
    }

    @Test func overlappingBlocksAreSideBySide() {
        let first = DateInterval(start: TestApp.at(9), end: TestApp.at(11))
        let second = DateInterval(start: TestApp.at(10), end: TestApp.at(12))
        let frames = grid.frames(of: .init(tracked: [first, second]), on: app.today, width: 100).tracked
        #expect(frames.map(\.minY) == [360, 400])
        #expect(frames.map(\.height) == [80, 80])
        #expect(frames[0].maxX <= frames[1].minX)
        let added = grid.frames(adding: second, to: \.tracked, of: .init(tracked: [first]), on: app.today, width: 100)
        #expect(added.added == frames[1])
        #expect(added.others.tracked == [frames[0]])
    }

    // MARK: Drags

    private func drag(from start: CGPoint, to end: CGPoint) {
        dragging.drag(from: start, to: end, grid: grid, model: app.model, editing: editing)
    }

    @Test func draggingABlockMovesIt() {
        drag(from: CGPoint(x: 200, y: 420 - 10), to: CGPoint(x: 200, y: 420 - 10 + 80))
        #expect(dragging.interval == DateInterval(start: TestApp.at(12), end: TestApp.at(12, 30)))
        #expect(app.history[1] == "10:00–10:30 Read mail")
        dragging.release()
        #expect(app.history[2] == "12:00–12:30 Read mail")
        #expect(app.store.undoManager.undoActionName == "Edit Time Entry")
        #expect(dragging.interval == nil)
    }

    @Test func draggingAnEdgeResizes() {
        // The end of "Write report", 10:40–12:00.
        drag(from: CGPoint(x: 200, y: 479), to: CGPoint(x: 200, y: 499))
        dragging.release()
        #expect(app.history[2] == "10:40–12:30 Write report")
    }

    @Test func draggingOverEmptySpaceCreates() {
        drag(from: CGPoint(x: 200, y: 480), to: CGPoint(x: 200, y: 520))
        dragging.release()
        #expect(editing.creating?.start == TestApp.at(12))
        #expect(editing.creating?.end == TestApp.at(13))
    }

    @Test func aCancelledDragChangesNothing() {
        let history = app.history
        drag(from: CGPoint(x: 200, y: 410), to: CGPoint(x: 200, y: 490))
        dragging.cancel()
        drag(from: CGPoint(x: 200, y: 410), to: CGPoint(x: 200, y: 500))
        dragging.release()
        #expect(app.history == history)
        #expect(editing.selection == nil)
    }
}
