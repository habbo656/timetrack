import Foundation
import Testing
import TimetrackCore

/// The copies of the stored models that views and editors use.
@MainActor
struct ValuesTests {
    let book = try! ProjectBook(inMemory: true, clock: { ProjectTests.monday })

    @Test func copiesHaveTheIdsAndValuesOfTheModels() throws {
        let acme = try book.createProject(name: "Acme", description: "Acme Portal", colorHex: "#3B82F6")
        try book.archive(acme)
        let entry = try book.start("Fix login", project: acme)
        let activity = try #require(entry.activity)

        #expect(ProjectValue(acme) == ProjectValue(id: acme.id, name: "Acme", description: "Acme Portal", colorHex: "#3B82F6", isArchived: true))
        #expect(ActivityValue(activity) == ActivityValue(id: activity.id, description: "Fix login", projectID: acme.id))
        let copy = try #require(TimeEntryValue(entry))
        #expect(copy == TimeEntryValue(id: entry.id, activityID: activity.id, start: ProjectTests.monday, end: nil))
        #expect(copy.isRunning)
    }

    /// 2026 has 53 Weeks from Monday to Sunday.
    @Test func weeksStartOnMondayAndAreNumberedAsInISO8601() throws {
        let calendar = Calendar.timetrack
        let sunday = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 3)))
        let week = try #require(calendar.dateInterval(of: .weekOfYear, for: sunday))
        #expect(calendar.component(.weekOfYear, from: sunday) == 53)
        #expect(calendar.dateComponents([.year, .month, .day], from: week.start) == DateComponents(year: 2026, month: 12, day: 28))
        #expect(calendar.timeZone == .autoupdatingCurrent)
    }
}
