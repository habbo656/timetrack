import Foundation
import Testing
@testable import TimetrackCore // only to store Target Hours as versions before #44 did

/// Target Hours as hours per week with working days, valid from a date (ticket #44).
@MainActor
struct TargetHoursTests {
    static let monday = TrackingTests.monday // 2026-12-14 00:00 UTC
    static let workdays: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    let calendar = TrackingTests.utc
    let clock = TestClock(now: monday.addingTimeInterval(9 * 3600))
    let book: ProjectBook

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
    }

    func at(day: Int, _ hour: Int = 0) -> Date {
        Self.monday.addingTimeInterval(Double(day * 86_400 + hour * 3600))
    }

    func set(hours: Int, _ days: Set<Weekday> = workdays, from day: Int) throws {
        try book.setTargetHours(weekMinutes: hours * 60, workingDays: days, validFrom: at(day: day, 12), calendar: calendar)
    }

    /// The Report's Target Hours of these Days, counted from the Monday.
    func targets(_ days: some Sequence<Int>, in book: ProjectBook? = nil) -> [Int] {
        (book ?? self.book).report(days: days.map { at(day: $0) }, calendar: calendar, roundingGridMinutes: 15, runningUntil: clock.now)
            .map(\.targetMinutes)
    }

    // MARK: Spreading

    @Test func theHoursAreSpreadEvenlyOverTheWorkingDays() throws {
        try book.setTargetHours(weekMinutes: 38 * 60 + 30, workingDays: Self.workdays, validFrom: at(day: 0), calendar: calendar)
        #expect(targets(0..<7) == [462, 462, 462, 462, 462, 0, 0])
    }

    @Test func leftoverMinutesGoToTheFirstWorkingDays() throws {
        // 20:00 on three Days is 6:40 each; two minutes more are left over.
        try book.setTargetHours(weekMinutes: 1202, workingDays: [.sunday, .tuesday, .thursday], validFrom: at(day: 0), calendar: calendar)
        #expect(targets(0..<7) == [0, 401, 0, 401, 0, 0, 400])
    }

    @Test func invalidHoursAreRefusedAndChangeNothing() throws {
        #expect(throws: TargetHoursError.noWorkingDay) { try book.setTargetHours(weekMinutes: 1, workingDays: [], validFrom: at(day: 0), calendar: calendar) }
        #expect(throws: TargetHoursError.moreThanADay) { try set(hours: 49, [.monday, .tuesday], from: 0) }
        #expect(throws: TargetHoursError.negative) { try set(hours: -1, from: 0) }
        #expect(targets(0..<2) == [480, 480])
        try set(hours: 48, [.monday, .tuesday], from: 0)
        #expect(targets(0..<3) == [1440, 1440, 0])
        try set(hours: 0, [], from: 0)
        #expect(targets(0..<3) == [0, 0, 0])
    }

    // MARK: Valid from

    @Test func aChangeAppliesFromItsDayOnAndEarlierDaysKeepTheirs() throws {
        try set(hours: 20, from: 2)
        #expect(targets(0..<5) == [480, 480, 240, 240, 240])
        clock.now = at(day: 3)
        try set(hours: 30, from: 9)
        #expect(targets([1, 2, 8, 9, 10]) == [480, 240, 240, 360, 360])
    }

    @Test func theDateMayLieInThePast() throws {
        try set(hours: 20, from: -14)
        #expect(targets([-17, -14, 0]) == [480, 240, 240])
        #expect(book.currentTargetHours(calendar: calendar).validFrom == at(day: -14))
        #expect(book.plannedTargetHours(calendar: calendar) == nil)
    }

    @Test func aPlannedChangeBecomesTheCurrentOneOnItsDate() throws {
        try set(hours: 20, [.monday, .tuesday], from: 7)
        #expect(book.currentTargetHours(calendar: calendar) == TargetHoursPeriod(validFrom: nil, weekMinutes: 2400, workingDays: Self.workdays))
        let planned = TargetHoursPeriod(validFrom: at(day: 7), weekMinutes: 1200, workingDays: [.monday, .tuesday])
        #expect(book.plannedTargetHours(calendar: calendar) == planned)
        clock.now = at(day: 7)
        #expect(book.currentTargetHours(calendar: calendar) == planned)
        #expect(book.plannedTargetHours(calendar: calendar) == nil)
    }

    @Test func aPlannedChangeCanBeRemoved() throws {
        try set(hours: 30, from: -1)
        try set(hours: 20, from: 7)
        try book.removePlannedTargetHours(calendar: calendar)
        #expect(book.plannedTargetHours(calendar: calendar) == nil)
        #expect(targets([0, 7]) == [360, 360])
    }

    // MARK: Replacing

    @Test func newTargetHoursReplaceThoseFromTheSameOrALaterDate() throws {
        try set(hours: 20, from: -14)
        try set(hours: 30, from: -7)
        #expect(book.targetHoursReplaced(from: at(day: -6), calendar: calendar).isEmpty)
        #expect(book.targetHoursReplaced(from: at(day: -7, 20), calendar: calendar).map(\.validFrom) == [at(day: -7)])
        #expect(book.targetHoursReplaced(from: at(day: -20), calendar: calendar).map(\.validFrom) == [at(day: -14), at(day: -7)])
        try set(hours: 35, from: -14)
        #expect(targets([-17, -14, -7, 0]) == [480, 420, 420, 420])
    }

    @Test func aNewPlannedChangeReplacesThePlannedOneAlsoWhenItIsLater() throws {
        try set(hours: 20, from: 7)
        #expect(book.targetHoursReplaced(from: at(day: 14), calendar: calendar).map(\.validFrom) == [at(day: 7)])
        try set(hours: 30, from: 14)
        #expect(book.plannedTargetHours(calendar: calendar)?.validFrom == at(day: 14))
        #expect(targets([7, 14]) == [480, 360])
    }

    @Test func aChangeFromTodayReplacesThePlannedOne() throws {
        try set(hours: 20, from: 7)
        try set(hours: 30, from: 0)
        #expect(book.plannedTargetHours(calendar: calendar) == nil)
        #expect(targets([0, 7]) == [360, 360])
    }

    // MARK: Report, export and Overtime Balance

    @Test func aDayOffHasNoTargetHoursAfterAChange() throws {
        try set(hours: 20, from: 1)
        try book.addDaysOff(from: at(day: 2), to: at(day: 2), calendar: calendar)
        #expect(targets(0..<4) == [480, 240, 0, 240])
    }

    @Test func theBalanceUsesTheTargetHoursOfEachDay() throws {
        try book.setOvertimeStartDate(at(day: 0), calendar: calendar)
        try set(hours: 20, from: 2)
        clock.now = at(day: 3, 9)
        // Monday and Tuesday 8:00, Wednesday and Thursday 4:00.
        #expect(book.overtimeBalanceMinutes(calendar: calendar, roundingGridMinutes: 15, asOf: clock.now) == -1440)
    }

    @Test func theExportUsesTheTargetHoursOfEachDay() throws {
        for day in 0...1 {
            clock.now = at(day: day, 8)
            try book.submitInputLine("Review")
            clock.now = at(day: day, 13)
            try book.stopTracking()
        }
        try set(hours: 20, from: 1)
        try book.setExportTemplate("{{#days}}{{target}} {{difference}};{{/days}}")
        let export = try book.markdownExport(days: [at(day: 0), at(day: 1)], period: .week, calendar: calendar,
                                             roundingGridMinutes: 15, runningUntil: clock.now)
        #expect(export.contains("8:00 −3:00;4:00 +1:00;"))
    }

    // MARK: Stored

    @Test func targetHoursStoredBeforeTheChangeStayValidUntilANewDate() throws {
        try reopening {
            $0.settingsForChange.targetMinutes = [480, 480, 480, 480, 360, 0, 120]
            try $0.save()
        } _: { book in
            book.clock = { clock.now }
            #expect(targets([-7, 0, 4, 5, 6], in: book) == [480, 480, 360, 0, 120])
            #expect(book.currentTargetHours(calendar: calendar)
                == TargetHoursPeriod(validFrom: nil, weekMinutes: 2400, workingDays: Self.workdays.union([.sunday])))
            try book.setTargetHours(weekMinutes: 1200, workingDays: Self.workdays, validFrom: at(day: 4), calendar: calendar)
            #expect(targets([-3, 3, 4, 6], in: book) == [360, 480, 240, 0])
        }
    }

    @Test func targetHoursPersist() throws {
        try reopening {
            try $0.setTargetHours(weekMinutes: 1200, workingDays: Self.workdays, validFrom: at(day: 2), calendar: calendar)
        } _: { book in
            #expect(targets(1...2, in: book) == [480, 240])
        }
    }

    /// Runs `change` on a store on disk, then `check` on the same store opened again.
    func reopening(_ change: (ProjectBook) throws -> Void, _ check: (ProjectBook) throws -> Void) throws {
        let url = URL.temporaryDirectory.appending(path: "TargetHoursTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do { try change(ProjectBook(url: url)) }
        try check(ProjectBook(url: url))
    }
}
