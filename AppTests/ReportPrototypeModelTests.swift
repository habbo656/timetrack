import Foundation
import Testing
@testable import TimetrackCore
import TimetrackMockData

@MainActor
struct ReportPrototypeModelTests {
    let app: TestApp
    var model: ReportPrototypeModel { app.model }

    init() throws { app = try TestApp() }

    /// Of December 2026.
    private func dayNumbers(_ days: [Date]) -> [Int] { days.map { app.calendar.component(.day, from: $0) } }

    @Test func aPeriodHasItsDays() {
        func days(_ period: ReportPeriod, weekend: Bool) -> [Int] {
            dayNumbers(model.days(period: period, anchor: LaunchOptions.now, showWeekend: weekend))
        }
        #expect(days(.day, weekend: false) == [16])
        #expect(days(.week, weekend: true) == Array(14...20))
        #expect(days(.week, weekend: false) == Array(14...18))
        #expect(days(.month, weekend: true) == Array(1...31))
        #expect(days(.month, weekend: false).count == 23)
    }

    /// The weekend's Day itself is shown, even when the weekend is hidden.
    @Test func aDayOnTheWeekendIsShown() {
        #expect(dayNumbers(model.days(period: .day, anchor: app.day(3), showWeekend: false)) == [19])
    }

    @Test func theMonthGridBeginsOnMonday() {
        let weeks = model.monthWeeks(anchor: LaunchOptions.now, showWeekend: true)
        #expect(weeks.count == 5)
        #expect(weeks.allSatisfy { $0.count == 7 })
        // 2026-12-01 is a Tuesday, the 31st a Thursday.
        #expect(weeks[0].map { $0 == nil } == [true, false, false, false, false, false, false])
        #expect(weeks[4].map { $0 == nil } == [false, false, false, false, true, true, true])
    }

    @Test func withoutTheWeekendTheGridHasFiveColumns() throws {
        // 2026-08-01 is a Saturday: the first row begins with Monday, the 3rd.
        let august = try #require(app.calendar.date(from: DateComponents(year: 2026, month: 8, day: 15)))
        let weeks = model.monthWeeks(anchor: august, showWeekend: false)
        #expect(weeks.allSatisfy { $0.count == 5 })
        #expect(dayNumbers(weeks[0].compactMap { $0 }) == Array(3...7))
        #expect(weeks.last?.compactMap { $0 }.count == 1)
    }

    @Test func shiftingGoesByPeriod() throws {
        let january = try #require(app.calendar.date(from: DateComponents(year: 2026, month: 1, day: 31)))
        #expect(dayNumbers([model.shifted(january, period: .month, by: 1)]) == [28])
        #expect(model.shifted(app.today, period: .week, by: -1) == app.day(-7))
        #expect(model.shifted(app.today, period: .day, by: 1) == app.day(1))
    }

    @Test func theReportGroupsTheDayByProject() throws {
        let day = try #require(model.periodReport(days: [app.today]).groups[app.today])
        #expect(day.segments.map(\.minutes) == [60, 30, 80, 60])
        #expect(day.segments.map(\.isRunning) == [false, false, false, true])
        let acme = try #require(day.projects.first { $0.project?.id == app.acme })
        #expect(acme.activities.map(\.minutes) == [120])
        #expect(day.projects.contains { $0.project == nil && $0.activities.count == 2 })
    }
}
