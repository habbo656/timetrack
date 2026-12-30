import Foundation
import Testing
import TimetrackCore
@testable import TimetrackDemoData

/// The demo data must exercise every case the windows render, whatever moment it is generated at.
struct DemoDataTests {
    static let calendar = Calendar.timetrack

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

    /// Isolated runs create these in their store; the demo history must keep pointing at them.
    @Test func demoProjectsHaveFixedIdsTheHistoryUses() {
        let data = DemoData.make(now: Self.moments[0])
        #expect(DemoData.demoProjects.map { $0.id.uuidString.suffix(4) } == ["0001", "0002", "0003", "0004"])
        #expect(Set(data.activities.compactMap { $0.projectID }) == Set(DemoData.demoProjects.map { $0.id }))
    }

    @Test func hasSeveralProjectsWithDistinctColoursOneArchived() {
        #expect(DemoData.demoProjects.count >= 3)
        #expect(Set(DemoData.demoProjects.map(\.colorHex)).count == DemoData.demoProjects.count)
        #expect(DemoData.demoProjects.filter { $0.isArchived }.count == 1)
    }

    @Test(arguments: moments)
    func hasActivitiesWithAndWithoutProject(now: Date) {
        let data = DemoData.make(now: now)
        #expect(data.activities.contains { $0.projectID == nil })
        #expect(data.activities.contains { $0.projectID != nil })
        let projects = Set(DemoData.demoProjects.map(\.id))
        #expect(data.activities.allSatisfy { activity in activity.projectID.map { projects.contains($0) } ?? true })
    }

    @Test(arguments: moments)
    func timeEntriesCoverAFullWeek(now: Date) {
        let data = DemoData.make(now: now)
        let days = Set(data.timeEntries.map { Self.calendar.startOfDay(for: $0.start) })
        let span = Self.calendar.dateComponents([.day], from: days.min()!, to: days.max()!).day!
        #expect(span >= 6)
        #expect(data.timeEntries.allSatisfy { data.activity($0.activityID) != nil })
    }

    @Test(arguments: moments)
    func oneTimeEntryCrossesMidnight(now: Date) {
        let data = DemoData.make(now: now)
        let crossing = data.timeEntries.filter { entry in
            guard let end = entry.end else { return false }
            return !Self.calendar.isDate(entry.start, inSameDayAs: end)
        }
        #expect(crossing.count == 1)
    }

    @Test(arguments: moments)
    func exactlyOneTimeEntryRunsAndEndsAreAfterStarts(now: Date) {
        let data = DemoData.make(now: now)
        #expect(data.timeEntries.filter { $0.isRunning }.count == 1)
        #expect(data.timeEntries.first { $0.isRunning }!.start < now)
        #expect(Self.calendar.isDate(data.timeEntries.first { $0.isRunning }!.start, inSameDayAs: now))
        #expect(data.timeEntries.allSatisfy { entry in entry.end.map { $0 > entry.start } ?? true })
    }

    @Test(arguments: moments)
    func timeEntriesNeverOverlap(now: Date) {
        let data = DemoData.make(now: now)
        let sorted = data.timeEntries.sorted { $0.start < $1.start }
        for (a, b) in zip(sorted, sorted.dropFirst()) {
            #expect((a.end ?? now) <= b.start, "\(a) overlaps \(b)")
        }
    }

    /// The Timeline must place them beside the next one (#97).
    @Test(arguments: moments)
    func hasShortTimeEntriesFollowedAtOnce(now: Date) {
        let data = DemoData.make(now: now)
        let short = data.timeEntries.filter { entry in entry.end.map { $0.timeIntervalSince(entry.start) <= 5 * 60 } ?? false }
        #expect(short.contains { entry in data.timeEntries.contains { $0.start == entry.end } })
    }

    @Test(arguments: moments)
    func projectSummariesIncludeEditedAndOutdated(now: Date) {
        let data = DemoData.make(now: now)
        #expect(data.projectSummaries.contains { $0.isEdited })
        #expect(data.projectSummaries.contains { $0.isOutdated })
        #expect(data.projectSummaries.contains { $0.projectID == nil })
    }

    @Test(arguments: moments)
    func hasADayOffWithoutTimeEntries(now: Date) {
        let data = DemoData.make(now: now)
        let dayOff = data.daysOff.first!.lowerBound
        #expect(!data.timeEntries.contains { Self.calendar.isDate($0.start, inSameDayAs: dayOff) })
    }

    /// In the afternoon, one lies over tracked time, one is ongoing and two overlap each other.
    @Test func plannedEntriesCoverTheCasesTheTimelineDraws() {
        let now = Self.date(2026, 12, 17, 15, 20), data = DemoData.make(now: now), plans = data.plannedEntries
        #expect(plans.contains { plan in data.timeEntries.contains { $0.start < plan.end && ($0.end ?? now) > plan.start } })
        #expect(plans.contains { $0.start < now && $0.end > now })
        #expect(plans.contains { plan in plans.contains { $0.id != plan.id && $0.start < plan.end && $0.end > plan.start } })
    }

    /// `--tracking off`.
    @Test func stoppingTrackingEndsTheRunningTimeEntry() throws {
        let data = DemoData.make(now: Self.moments[2])
        let running = try #require(data.timeEntries.first { $0.isRunning })
        let stopped = data.stoppingTracking(at: Self.moments[2])
        #expect(stopped.timeEntries.count == data.timeEntries.count)
        #expect(stopped.timeEntries.first { $0.id == running.id }?.end == Self.moments[2])
        // Without a length it disappears.
        #expect(data.stoppingTracking(at: running.start).timeEntries == data.timeEntries.filter { !$0.isRunning })
    }
}
