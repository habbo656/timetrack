import Foundation
import Testing
@testable import TimetrackCore // only to make saving fail

/// What happens when the store cannot be written (ticket #94): commands throw, and everything is as before.
@MainActor
struct SaveFailureTests {
    static let nine = Date(timeIntervalSinceReferenceDate: 818_899_200 + 9 * 3600) // 2026-12-14 09:00 UTC
    struct DiskFull: Error {}
    let clock = TestClock(now: nine)
    let book: ProjectBook

    init() throws {
        let clock = clock
        book = try ProjectBook(inMemory: true, clock: { clock.now })
    }

    func at(_ minutes: Double) -> Date { Self.nine.addingTimeInterval(minutes * 60) }
    func setClock(_ minutes: Double) { clock.now = at(minutes) }

    /// Descriptions, starts and ends as stored.
    var history: [String] {
        book.timeEntries.map { entry in
            @MainActor func minutes(_ date: Date) -> Int { Int(date.timeIntervalSince(Self.nine) / 60) }
            return "\(entry.activity?.descriptionText ?? "–") \(minutes(entry.start))-\(entry.end.map { "\(minutes($0))" } ?? "")"
        }
    }

    func failingToSave(_ body: () throws -> Void) {
        book.simulatedSaveFailure = DiskFull()
        defer { book.simulatedSaveFailure = nil }
        #expect(throws: DiskFull.self) { try body() }
    }

    /// "Meeting" from 09:00, away from 09:30 to 10:00, asked.
    func leaveForHalfAnHour() throws {
        try book.start("Meeting", project: nil)
        setClock(30)
        book.screenLocked()
        setClock(60)
        book.screenUnlocked()
    }

    @Test func aFailedStartKeepsWhatWasTracked() throws {
        try book.start("Meeting", project: nil)
        setClock(30)
        failingToSave { try book.start("Email", project: nil) }
        #expect(history == ["Meeting 0-"])
        #expect(book.activities.map(\.descriptionText) == ["Meeting"])
        try book.start("Email", project: nil)
        #expect(history == ["Meeting 0-30", "Email 30-"])
    }

    @Test func aFailedStopKeepsTracking() throws {
        try book.start("Meeting", project: nil)
        setClock(30)
        failingToSave { try book.stopTracking() }
        #expect(history == ["Meeting 0-"])
        try book.stopTracking()
        #expect(history == ["Meeting 0-30"])
    }

    @Test func aTimeEntryIsReportedAsDiscardedOnlyOnceThatIsSaved() throws {
        var discarded: [String] = []
        book.onDiscard = { discarded.append($0.activityDescription) }
        try book.start("Meeting", project: nil)
        failingToSave { try book.stopTracking() }
        #expect(discarded.isEmpty)
        #expect(history == ["Meeting 0-"])
        try book.stopTracking()
        #expect(discarded == ["Meeting"])
    }

    @Test(arguments: ["last", "new", "discard"], [true, false])
    func aFailedAnswerKeepsTheQuestion(choice: String, thenTracking: Bool) throws {
        let assignment: AwayTimeAssignment = switch choice {
        case "last": .lastActivity
        case "new": .activity(description: "Lunch", project: nil)
        default: .discard
        }
        try leaveForHalfAnHour()
        let question = try #require(book.pendingAwayTime)
        failingToSave { try book.resolveAwayTime(assignment, thenTracking: thenTracking) }
        #expect(book.pendingAwayTime == question)
        #expect(history == ["Meeting 0-30"])
        try book.resolveAwayTime(assignment, thenTracking: thenTracking)
        #expect(book.pendingAwayTime == nil)
        #expect((book.runningTimeEntry != nil) == thenTracking)
    }

    @Test func aFailedAnswerKeepsATimeEntryWithoutLength() throws {
        try book.start("Meeting", project: nil)
        book.screenLocked()
        setClock(60)
        book.screenUnlocked()
        failingToSave { try book.resolveAwayTime(.discard, thenTracking: false) }
        #expect(book.pendingAwayTime?.lastActivity.descriptionText == "Meeting")
        try book.resolveAwayTime(.lastActivity, thenTracking: false)
        #expect(history == ["Meeting 0-60"])
    }

    @Test(arguments: [true, false]) func aLockThatCouldNotBeSavedIsStillAskedAbout(discards: Bool) throws {
        try book.start("Meeting", project: nil)
        setClock(30)
        book.simulatedSaveFailure = DiskFull()
        book.screenLocked()
        book.simulatedSaveFailure = nil
        setClock(60)
        book.screenUnlocked()
        #expect(book.pendingAwayTime?.start == at(30))
        if discards {
            try book.resolveAwayTime(.discard, thenTracking: false)
            #expect(history == ["Meeting 0-30"])
        } else {
            try book.resolveAwayTime(.activity(description: "Lunch", project: nil), thenTracking: true)
            #expect(history == ["Meeting 0-30", "Lunch 30-"])
        }
    }

    @Test func aShortLockThatCannotGoOnByItselfIsAskedAbout() throws {
        try book.start("Meeting", project: nil)
        setClock(30)
        book.screenLocked()
        setClock(32)
        book.simulatedSaveFailure = DiskFull()
        book.screenUnlocked()
        book.simulatedSaveFailure = nil
        #expect(book.pendingAwayTime?.minutes == 2)
        try book.resolveAwayTime(.lastActivity, thenTracking: true)
        #expect(history == ["Meeting 0-"])
    }

    @Test func aFailedSettingKeepsTheStoredValue() throws {
        try book.setGapLimitMinutes(20)
        failingToSave { try book.setGapLimitMinutes(30) }
        #expect(book.gapLimitMinutes == 20)
    }

    @Test func changesSavedAtOnceAreStoredTogetherOrNotAtAll() throws {
        let book = try ProjectBook(inMemory: true)
        #expect(throws: DiskFull.self) {
            try book.savingOnce {
                try book.setGapLimitMinutes(60)
                throw DiskFull()
            }
        }
        #expect(book.gapLimitMinutes == 15)
        try book.savingOnce {
            try book.setGapLimitMinutes(60)
            try book.setInactivityMinutes(20)
        }
        #expect(!book.context.hasChanges)
        #expect(book.gapLimitMinutes == 60 && book.inactivityMinutes == 20)
        // Later changes save by themselves again.
        try book.setGapLimitMinutes(30)
        #expect(!book.context.hasChanges)
    }
}
