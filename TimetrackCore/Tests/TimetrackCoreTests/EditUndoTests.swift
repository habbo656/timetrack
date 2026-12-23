import Foundation
import Testing
import TimetrackCore

/// Undoing edits in the Report (ticket #53). The history: "Fix login" @Acme 9:00–10:00, "Read mail" 10:00–10:30, a gap,
/// "Fix login" @Acme running since 11:00; it is 12:00.
@MainActor
struct EditUndoTests {
    typealias Edit = @MainActor @Sendable (EditUndoTests) throws -> Void

    let clock = TestClock(now: ReportTests.monday)
    let book: ProjectBook
    let acme: Project
    let calendar = TrackingTests.utc

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
        acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        for (time, text) in [(at(9), "Fix login @Acme"), (at(10), "Read mail"), (at(10, 30), "stop"), (at(11), "Fix login @Acme")] {
            clock.now = time
            try book.submitInputLine(text)
        }
        clock.now = at(12)
        try book.addDaysOff(from: at(48), to: at(72), calendar: calendar)
    }

    func at(_ hour: Int, _ minute: Int = 0) -> Date {
        ReportTests.monday.addingTimeInterval(Double(hour * 3600 + minute * 60))
    }

    func entry(at start: Date) throws -> TimeEntry {
        try #require(book.timeEntries.first { $0.start == start })
    }

    /// Every Time Entry as "9:00–10:00 Fix login @Acme".
    var history: [String] {
        func time(_ date: Date) -> String {
            let minutes = Int(date.timeIntervalSince(ReportTests.monday) / 60)
            return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
        }
        return book.timeEntries.map { "\(time($0.start))–\($0.end.map(time) ?? "") \($0.activity.map(book.inputText) ?? "?")" }
    }

    /// All an edit can change, ids included.
    struct State: Equatable {
        let history: [String]
        let entries: [UUID]
        let entryActivities: [UUID?]
        let activities: Set<UUID>
        let daysOff: [DaysOffPeriod]
    }

    var state: State {
        State(history: history, entries: book.timeEntries.map(\.id), entryActivities: book.timeEntries.map { $0.activity?.id },
              activities: Set(book.activities.map(\.id)), daysOff: book.daysOff(calendar: calendar))
    }

    func edit(_ edit: () throws -> Void) throws -> EditUndo {
        try #require(try book.recordingUndo(of: edit))
    }

    static let unchanged = ["9:00–10:00 Fix login @Acme", "10:00–10:30 Read mail", "11:00– Fix login @Acme"]

    /// Each kind of edit on the history above.
    nonisolated static let edits: [(name: String, apply: Edit)] = [
        ("change times", { try $0.book.update($0.entry(at: $0.at(10)), start: $0.at(10, 5), end: $0.at(10, 45), description: "Read mail", project: nil) }),
        ("reassign", { try $0.book.update($0.entry(at: $0.at(10)), start: $0.at(10), end: $0.at(10, 30), description: "Fix login", project: $0.acme) }),
        ("change the running one", { try $0.book.update($0.entry(at: $0.at(11)), start: $0.at(10, 40), end: nil, description: "Call", project: nil) }),
        ("create", { try $0.book.createTimeEntry("Plan", project: $0.acme, start: $0.at(8), end: $0.at(9)) }),
        ("split", { try $0.book.split($0.entry(at: $0.at(9)), at: $0.at(9, 20)) }),
        ("split the running one", { try $0.book.split($0.entry(at: $0.at(11)), at: $0.at(11, 20)) }),
        ("merge", { try $0.book.merge($0.entry(at: $0.at(9)), with: $0.entry(at: $0.at(10))) }),
        ("delete", { try $0.book.delete($0.entry(at: $0.at(10))) }),
        ("delete the running one", { try $0.book.delete($0.entry(at: $0.at(11))) }),
        ("change an Activity", { try $0.book.update(#require($0.entry(at: $0.at(9)).activity), description: "Fix logout", project: nil) }),
        ("merge Activities", { try $0.book.update(#require($0.entry(at: $0.at(10)).activity), description: "Fix login", project: $0.acme, merging: true) }),
        ("fill gaps", { try $0.book.setGapLimitMinutes(60); try $0.book.fillGaps(days: [$0.at(0)], calendar: $0.calendar) }),
        ("add Days Off", { try $0.book.addDaysOff(from: $0.at(240), to: $0.at(240), calendar: $0.calendar) }),
        ("change Days Off", { try $0.book.changeDaysOff($0.book.daysOff(calendar: $0.calendar)[0].id, from: $0.at(24), to: $0.at(24), calendar: $0.calendar) }),
        ("remove Days Off", { try $0.book.removeDaysOff($0.book.daysOff(calendar: $0.calendar)[0].id) }),
    ]

    @Test(arguments: edits.indices) func everyKindOfEditIsUndone(index: Int) throws {
        let before = state
        let undo = try edit { try Self.edits[index].apply(self) }
        #expect(state != before, "\(Self.edits[index].name)")
        try book.undo(undo)
        #expect(state == before, "\(Self.edits[index].name)")
    }

    @Test func severalEditsAreUndoneOneByOneLatestFirst() throws {
        var states: [State] = [], undos: [EditUndo] = []
        let edits: [() throws -> Void] = [
            { try book.update(try entry(at: at(10)), start: at(10), end: at(10, 45), description: "Read mail", project: nil) },
            { try book.split(try entry(at: at(10)), at: at(10, 15)) },
            { try book.update(try #require(try entry(at: at(10)).activity), description: "Answer mail", project: acme) },
            { try book.delete(try entry(at: at(10))) },
            { try book.delete(try entry(at: at(10, 15))) },
            { try book.removeDaysOff(book.daysOff(calendar: calendar)[0].id) },
            { try book.createTimeEntry("Answer mail", project: acme, start: at(10), end: at(10, 5)) },
            { try book.split(try entry(at: at(11)), at: at(11, 30)) },
            { try book.delete(try entry(at: at(11, 30))) },
        ]
        for apply in edits {
            states.append(state)
            undos.append(try edit(apply))
        }
        while let undo = undos.popLast(), let before = states.popLast() {
            try book.undo(undo)
            #expect(state == before)
        }
        #expect(history == Self.unchanged)
    }

    @Test func anEditThatChangesNothingHasNoUndo() throws {
        #expect(try book.recordingUndo { try book.addDaysOff(from: at(48), to: at(72), calendar: calendar) } == nil)
        #expect(throws: TimeEntryEditError.self) {
            try book.recordingUndo { try book.update(try entry(at: at(10)), start: at(9), end: at(10, 30), description: "Call", project: nil) }
        }
    }

    // MARK: Tracking since the edit

    @Test func theDeletedRunningTimeEntryRunsAgainAndTheReminderIsOff() throws {
        let undo = try edit { try book.delete(try entry(at: at(11))) }
        clock.now = at(12, 30)
        #expect(book.isNoTimerReminderDue)
        try book.undo(undo)
        #expect(history == Self.unchanged)
        #expect(!book.isNoTimerReminderDue)
    }

    @Test(arguments: [false, true]) func theDeletedRunningTimeEntryEndsWhereALaterOneStarts(stopped: Bool) throws {
        let undo = try edit { try book.delete(try entry(at: at(11))) }
        clock.now = at(12, 10)
        try book.start("Call", project: nil)
        clock.now = at(12, 20)
        if stopped { try book.stopTracking() }
        try book.undo(undo)
        #expect(Array(history.suffix(2)) == ["11:00–12:10 Fix login @Acme", stopped ? "12:10–12:20 Call" : "12:10– Call"])
    }

    @Test func aRunningTimeEntryKeepsTheEndItGotSince() throws {
        let undo = try edit { try book.split(try entry(at: at(11)), at: at(11, 30)) }
        clock.now = at(13)
        try book.stopTracking()
        try book.undo(undo)
        #expect(history.last == "11:00–13:00 Fix login @Acme")
    }

    @Test func anActivityTrackedAgainSinceIsNotDoubled() throws {
        let mail = try #require(try entry(at: at(10)).activity?.id)
        let undo = try edit { try book.delete(try entry(at: at(10))) }
        try book.start("Read mail", project: nil)
        try book.undo(undo)
        #expect(history == ["9:00–10:00 Fix login @Acme", "10:00–10:30 Read mail", "11:00–12:00 Fix login @Acme", "12:00– Read mail"])
        #expect(book.activities.count == 2)
        #expect(try entry(at: at(10)).activity?.id == mail)
        #expect(try entry(at: at(12)).activity?.id == mail)
    }

    @Test func undoingACreatedTimeEntryKeepsItsActivityWhenTrackedSince() throws {
        let undo = try edit { try book.createTimeEntry("Plan", project: nil, start: at(8), end: at(9)) }
        try book.start("Plan", project: nil)
        try book.undo(undo)
        #expect(history == ["9:00–10:00 Fix login @Acme", "10:00–10:30 Read mail", "11:00–12:00 Fix login @Acme", "12:00– Plan"])
    }

    // MARK: Refused

    @Test func undoIsRefusedWhenItWouldOverlapWhatWasTrackedSince() throws {
        let undo = try edit { try book.delete(try entry(at: at(10))) }
        try book.createTimeEntry("Call", project: nil, start: at(10, 15), end: at(10, 45))
        let changed = state
        #expect(throws: EditUndoError.changedSince) { try book.undo(undo) }
        #expect(state == changed)
    }

    @Test func undoIsRefusedWhenTheTimeEntryIsGoneOrItsProjectDeleted() throws {
        let created = try edit { try book.createTimeEntry("Plan", project: nil, start: at(8), end: at(9)) }
        try book.delete(try entry(at: at(8)))
        #expect(throws: EditUndoError.changedSince) { try book.undo(created) }

        let beta = try book.createProject(name: "Beta", description: nil, colorHex: "#10B981")
        try book.createTimeEntry("Plan", project: beta, start: at(8), end: at(9))
        let deleted = try edit { try book.delete(try entry(at: at(8))) }
        try book.delete(beta)
        #expect(throws: EditUndoError.changedSince) { try book.undo(deleted) }
        #expect(history == Self.unchanged)
    }
}
