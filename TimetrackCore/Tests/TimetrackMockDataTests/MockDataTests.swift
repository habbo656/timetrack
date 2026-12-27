import Foundation
import Testing
@testable import TimetrackMockData

/// The mock data must exercise every case the Phase 1 UI renders, whatever moment it is generated at.
struct MockDataTests {
    static let calendar = MockData.calendar

    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    /// Just after midnight (twice), a Wednesday afternoon, Sunday late evening.
    static let moments = [
        date(2026, 12, 14, 0, 30),
        date(2026, 12, 15, 0, 10),
        date(2026, 12, 16, 15, 0),
        date(2026, 12, 20, 23, 0),
    ]

    /// The app seeds these into its Project store; the mock history must keep pointing at them.
    @Test func demoProjectsHaveFixedIdsTheHistoryUses() {
        let data = MockData.make(now: Self.moments[0])
        #expect(MockData.demoProjects.map { $0.id.uuidString.suffix(4) } == ["0001", "0002", "0003", "0004"])
        #expect(data.projects == MockData.demoProjects)
        #expect(Set(data.activities.compactMap { $0.projectID }) == Set(MockData.demoProjects.map { $0.id }))
    }

    @Test(arguments: moments)
    func hasSeveralProjectsWithDistinctColoursOneArchived(now: Date) {
        let data = MockData.make(now: now)
        #expect(data.projects.count >= 3)
        #expect(Set(data.projects.map(\.colorHex)).count == data.projects.count)
        #expect(data.projects.filter { $0.isArchived }.count == 1)
    }

    @Test(arguments: moments)
    func hasActivitiesWithAndWithoutProject(now: Date) {
        let data = MockData.make(now: now)
        #expect(data.activities.contains { $0.projectID == nil })
        #expect(data.activities.contains { $0.projectID != nil })
        #expect(data.activities.allSatisfy { $0.projectID == nil || data.project($0.projectID) != nil })
    }

    @Test(arguments: moments)
    func timeEntriesCoverAFullWeek(now: Date) {
        let data = MockData.make(now: now)
        let days = Set(data.timeEntries.map { Self.calendar.startOfDay(for: $0.start) })
        let span = Self.calendar.dateComponents([.day], from: days.min()!, to: days.max()!).day!
        #expect(span >= 6)
        #expect(data.timeEntries.allSatisfy { data.activity($0.activityID) != nil })
    }

    @Test(arguments: moments)
    func oneTimeEntryCrossesMidnight(now: Date) {
        let data = MockData.make(now: now)
        let crossing = data.timeEntries.filter { entry in
            guard let end = entry.end else { return false }
            return !Self.calendar.isDate(entry.start, inSameDayAs: end)
        }
        #expect(crossing.count == 1)
    }

    @Test(arguments: moments)
    func exactlyOneTimeEntryRunsAndEndsAreAfterStarts(now: Date) {
        let data = MockData.make(now: now)
        #expect(data.timeEntries.filter { $0.isRunning }.count == 1)
        #expect(data.runningTimeEntry!.start < now)
        #expect(Self.calendar.isDate(data.runningTimeEntry!.start, inSameDayAs: now))
        #expect(data.timeEntries.allSatisfy { entry in entry.end.map { $0 > entry.start } ?? true })
    }

    @Test(arguments: moments)
    func timeEntriesNeverOverlap(now: Date) {
        let data = MockData.make(now: now)
        let sorted = data.timeEntries.sorted { $0.start < $1.start }
        for (a, b) in zip(sorted, sorted.dropFirst()) {
            #expect((a.end ?? now) <= b.start, "\(a) overlaps \(b)")
        }
    }

    /// The Timeline must place them beside the next one (#97).
    @Test(arguments: moments)
    func hasShortTimeEntriesFollowedAtOnce(now: Date) {
        let data = MockData.make(now: now)
        let short = data.timeEntries.filter { entry in entry.end.map { $0.timeIntervalSince(entry.start) <= 5 * 60 } ?? false }
        #expect(short.contains { entry in data.timeEntries.contains { $0.start == entry.end } })
    }

    @Test(arguments: moments)
    func projectSummariesIncludeEditedAndOutdated(now: Date) {
        let data = MockData.make(now: now)
        #expect(data.projectSummaries.contains { $0.isEdited })
        #expect(data.projectSummaries.contains { $0.isOutdated })
        #expect(data.projectSummaries.contains { $0.projectID == nil })
    }

    @Test(arguments: moments)
    func hasADayOffWithoutTimeEntries(now: Date) {
        let data = MockData.make(now: now)
        let dayOff = data.daysOff.first!.lowerBound
        #expect(!data.timeEntries.contains { Self.calendar.isDate($0.start, inSameDayAs: dayOff) })
    }
}
