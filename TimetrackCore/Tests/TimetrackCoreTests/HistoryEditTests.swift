import Foundation
import Testing
import TimetrackCore

/// Writing the Report editors' result into the store (ticket #21, until #24 brings the core's own edit commands):
/// the history given replaces the stored Activities and Time Entries, matched by id.
@MainActor
struct HistoryEditTests {
    let clock = TestClock(now: ReportTests.monday.addingTimeInterval(9 * 3600))
    let book: ProjectBook
    let acme: Project

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
    }

    func at(_ hour: Int, _ minute: Int = 0) -> Date {
        ReportTests.monday.addingTimeInterval(Double(hour * 3600 + minute * 60))
    }

    func track(_ text: String, from start: Date, to end: Date?) throws {
        clock.now = start
        try book.submitInputLine(text)
        guard let end else { return }
        clock.now = end
        try book.stopTracking()
    }

    func records() -> (activities: [HistoryActivity], timeEntries: [HistoryTimeEntry]) {
        (book.activities.map { HistoryActivity(id: $0.id, description: $0.descriptionText, projectID: $0.project?.id) },
         book.timeEntries.map { HistoryTimeEntry(id: $0.id, activityID: $0.activity!.id, start: $0.start, end: $0.end) })
    }

    @Test func changedTimesAndDeletedTimeEntriesAreStored() throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try track("Read mail", from: at(10), to: at(10, 30))
        var (activities, entries) = records()
        entries[0].end = at(9, 45)
        entries.remove(at: 1)
        activities.removeAll { $0.description == "Read mail" }

        try book.replaceHistory(activities: activities, timeEntries: entries)

        #expect(book.timeEntries.map(\.end) == [at(9, 45)])
        #expect(book.activities.map(\.descriptionText) == ["Fix login"])
    }

    @Test func newAndRenamedActivitiesAndNewTimeEntriesAreStored() throws {
        try track("Fix login @Acme", from: at(9), to: nil)
        var (activities, entries) = records()
        let running = entries[0]
        activities[0].description = "Fix logout"
        activities[0].projectID = nil
        let added = HistoryActivity(id: UUID(), description: "Plan", projectID: acme.id)
        activities.append(added)
        entries.insert(HistoryTimeEntry(id: UUID(), activityID: added.id, start: at(8), end: at(8, 30)), at: 0)

        try book.replaceHistory(activities: activities, timeEntries: entries)

        #expect(book.timeEntries.map { $0.activity?.descriptionText } == ["Plan", "Fix logout"])
        #expect(book.timeEntries.map { $0.activity?.project?.name } == ["Acme", nil])
        #expect(book.runningTimeEntry?.id == running.id)
        #expect(book.activities.count == 2)
    }

    @Test func aTimeEntryMovedToAnotherActivityKeepsItsId() throws {
        try track("Fix login @Acme", from: at(9), to: at(10))
        try track("Read mail", from: at(10), to: at(11))
        var (activities, entries) = records()
        let mail = activities.first { $0.description == "Read mail" }!
        entries[0].activityID = mail.id
        activities.removeAll { $0.description == "Fix login" }

        try book.replaceHistory(activities: activities, timeEntries: entries)

        #expect(book.timeEntries.map { $0.activity?.descriptionText } == ["Read mail", "Read mail"])
        #expect(book.timeEntries.map(\.id) == entries.map(\.id))
        #expect(book.activities.map(\.descriptionText) == ["Read mail"])
    }
}
