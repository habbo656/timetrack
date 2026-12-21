import Foundation
import Testing
import TimetrackMockData

/// The prototype's Report editing on mock data: Time Entries and Activities.
struct TimeEntryEditingTests {
    /// Wednesday 15:00; "Checkout API" @Acme runs since 14:20. Tuesday: "Sort emails" 9:00–9:30,
    /// "Landing page layout" 9:30–12:15, "Checkout API" 13:00–15:30, "Support tickets" 15:30–17:45.
    static let now = at(16, 15, 0)
    let data = MockData.make(now: TimeEntryEditingTests.now)

    static func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        MockDataTests.date(2026, 12, day, hour, minute)
    }

    func entry(startingAt start: Date, in data: MockDataSet? = nil) throws -> MockTimeEntry {
        try #require((data ?? self.data).timeEntries.first { $0.start == start })
    }

    func activity(of entry: MockTimeEntry, in data: MockDataSet) -> MockActivity? {
        data.activity(entry.activityID)
    }

    // MARK: Start and end

    @Test func startAndEndCanBeChanged() throws {
        let checkout = try entry(startingAt: Self.at(15, 13, 0))
        let edited = try data.changingTimeEntry(checkout.id, start: Self.at(15, 12, 45), end: Self.at(15, 15, 0), now: Self.now).get()

        let result = try entry(startingAt: Self.at(15, 12, 45), in: edited)
        #expect(result.id == checkout.id)
        #expect(result.end == Self.at(15, 15, 0))
    }

    @Test func anOverlapIsRefusedNamingTheConflictingTimeEntry() throws {
        let checkout = try entry(startingAt: Self.at(15, 13, 0))
        let landing = try entry(startingAt: Self.at(15, 9, 30))

        #expect(throws: TimeEntryEditError.overlaps(landing)) {
            try data.changingTimeEntry(checkout.id, start: Self.at(15, 12, 0), end: checkout.end, now: Self.now).get()
        }
    }

    @Test func theEndMustBeAfterTheStartAndNotInTheFuture() throws {
        let checkout = try entry(startingAt: Self.at(15, 13, 0))
        #expect(throws: TimeEntryEditError.endNotAfterStart) {
            try data.changingTimeEntry(checkout.id, start: Self.at(15, 13, 0), end: Self.at(15, 13, 0), now: Self.now).get()
        }
        #expect(throws: TimeEntryEditError.inFuture) {
            try data.changingTimeEntry(checkout.id, start: Self.at(16, 14, 0), end: Self.at(16, 15, 1), now: Self.now).get()
        }
    }

    @Test func onlyTheStartOfTheRunningTimeEntryCanBeChanged() throws {
        let running = try #require(data.runningTimeEntry)
        let edited = try data.changingTimeEntry(running.id, start: Self.at(16, 14, 30), end: Self.at(16, 14, 50), now: Self.now).get()

        #expect(edited.runningTimeEntry?.id == running.id)
        #expect(edited.runningTimeEntry?.start == Self.at(16, 14, 30))
        #expect(throws: TimeEntryEditError.inFuture) {
            try data.changingTimeEntry(running.id, start: Self.at(16, 15, 1), end: nil, now: Self.now).get()
        }
    }

    // MARK: Create

    @Test func aNewTimeEntryReusesAnExistingActivity() throws {
        let created = try data.addingTimeEntry(
            description: "Sort emails", projectID: nil, start: Self.at(15, 12, 20), end: Self.at(15, 12, 50), now: Self.now).get()

        let new = try entry(startingAt: Self.at(15, 12, 20), in: created)
        #expect(new.end == Self.at(15, 12, 50))
        #expect(new.activityID == (try entry(startingAt: Self.at(15, 9, 0))).activityID)
        #expect(created.activities.count == data.activities.count)
    }

    @Test func aNewTimeEntryMustNotOverlap() throws {
        let landing = try entry(startingAt: Self.at(15, 9, 30))
        #expect(throws: TimeEntryEditError.overlaps(landing)) {
            try data.addingTimeEntry(description: "Call", projectID: nil, start: Self.at(15, 12, 0), end: Self.at(15, 12, 30), now: Self.now).get()
        }
    }

    @Test func aNewTimeEntryDefaultsToThirtyMinutesOnTheFiveMinuteGrid() {
        #expect(data.defaultInterval(at: Self.at(15, 18, 13), now: Self.now)
            == DateInterval(start: Self.at(15, 18, 10), end: Self.at(15, 18, 40)))
    }

    @Test func theDefaultIntervalFitsBetweenItsNeighboursAndNow() {
        // Tuesday's gap 12:15–13:00.
        #expect(data.defaultInterval(at: Self.at(15, 12, 50), now: Self.now)
            == DateInterval(start: Self.at(15, 12, 50), end: Self.at(15, 13, 0)))
        let idle = data.stoppingTracking(at: Self.at(16, 14, 32))
        #expect(idle.defaultInterval(at: Self.at(16, 14, 34), now: Self.now)
            == DateInterval(start: Self.at(16, 14, 32), end: Self.now))
    }

    @Test func thereIsNoDefaultIntervalInsideATimeEntryOrInTheFuture() {
        #expect(data.defaultInterval(at: Self.at(15, 14, 0), now: Self.now) == nil)
        #expect(data.defaultInterval(at: Self.at(16, 16, 0), now: Self.now) == nil)
    }

    // MARK: Split and merge

    @Test func splittingYieldsTwoAdjacentTimeEntriesOfTheSameActivity() throws {
        let checkout = try entry(startingAt: Self.at(15, 13, 0))
        let split = try data.splittingTimeEntry(checkout.id, at: Self.at(15, 14, 0), now: Self.now).get()

        #expect(try entry(startingAt: Self.at(15, 13, 0), in: split).end == Self.at(15, 14, 0))
        let second = try entry(startingAt: Self.at(15, 14, 0), in: split)
        #expect(second.end == Self.at(15, 15, 30))
        #expect(second.activityID == checkout.activityID)
    }

    @Test func splittingTheRunningTimeEntryKeepsItsSecondPartRunning() throws {
        let running = try #require(data.runningTimeEntry)
        let split = try data.splittingTimeEntry(running.id, at: Self.at(16, 14, 40), now: Self.now).get()

        #expect(split.runningTimeEntry?.start == Self.at(16, 14, 40))
        #expect(try entry(startingAt: running.start, in: split).end == Self.at(16, 14, 40))
    }

    @Test func aTimeEntryCanOnlyBeSplitInside() throws {
        let checkout = try entry(startingAt: Self.at(15, 13, 0))
        for moment in [Self.at(15, 13, 0), Self.at(15, 15, 30)] {
            #expect(throws: TimeEntryEditError.splitOutside) {
                try data.splittingTimeEntry(checkout.id, at: moment, now: Self.now).get()
            }
        }
    }

    @Test func onlyDirectlyAdjacentTimeEntriesCanBeMerged() throws {
        let checkout = try entry(startingAt: Self.at(15, 13, 0)) // a gap before, none after
        let neighbours = data.adjacentTimeEntries(to: checkout.id)
        #expect(neighbours.previous == nil)
        #expect(neighbours.next?.start == Self.at(15, 15, 30))
    }

    @Test func mergingUndoesASplit() throws {
        let checkout = try entry(startingAt: Self.at(15, 13, 0))
        let split = try data.splittingTimeEntry(checkout.id, at: Self.at(15, 14, 0), now: Self.now).get()
        let second = try entry(startingAt: Self.at(15, 14, 0), in: split)

        let merged = split.mergingTimeEntry(second.id, with: checkout.id)
        #expect(merged.timeEntries.count == data.timeEntries.count)
        #expect(try entry(startingAt: Self.at(15, 13, 0), in: merged).end == Self.at(15, 15, 30))
    }

    @Test func mergingDifferentActivitiesKeepsTheOneMergedFrom() throws {
        let checkout = try entry(startingAt: Self.at(15, 13, 0))
        let support = try entry(startingAt: Self.at(15, 15, 30))
        let merged = data.mergingTimeEntry(checkout.id, with: support.id)

        let result = try entry(startingAt: Self.at(15, 13, 0), in: merged)
        #expect(result.end == Self.at(15, 17, 45))
        #expect(result.activityID == checkout.activityID)
    }

    @Test func mergingWithTheRunningTimeEntryKeepsItRunning() throws {
        let running = try #require(data.runningTimeEntry)
        let split = try data.splittingTimeEntry(running.id, at: Self.at(16, 14, 40), now: Self.now).get()
        let first = try entry(startingAt: running.start, in: split)
        let merged = split.mergingTimeEntry(first.id, with: try #require(split.runningTimeEntry).id)
        #expect(merged.runningTimeEntry?.start == running.start)
    }

    // MARK: Reassign and delete

    @Test func reassigningMovesOneTimeEntryOnly() throws {
        let checkout = try entry(startingAt: Self.at(15, 13, 0))
        let edited = data.reassigningTimeEntry(checkout.id, description: "Client call", projectID: nil)

        #expect(activity(of: try entry(startingAt: Self.at(15, 13, 0), in: edited), in: edited)?.description == "Client call")
        #expect(edited.timeEntries.filter { $0.activityID == checkout.activityID }.count
            == data.timeEntries.filter { $0.activityID == checkout.activityID }.count - 1)
    }

    @Test func anActivityDisappearsWithItsLastTimeEntry() throws {
        let export = try entry(startingAt: Self.at(7, 18, 0)) // "Data export script", the only one
        #expect(!data.deletingTimeEntry(export.id).activities.contains { $0.description == "Data export script" })
        #expect(!data.reassigningTimeEntry(export.id, description: "Sort emails", projectID: nil)
            .activities.contains { $0.description == "Data export script" })

        let checkout = try entry(startingAt: Self.at(15, 13, 0))
        let deleted = data.deletingTimeEntry(checkout.id)
        #expect(!deleted.timeEntries.contains { $0.id == checkout.id })
        #expect(deleted.activities.count == data.activities.count)
    }

    // MARK: Activity

    func activity(_ description: String, in data: MockDataSet? = nil) throws -> MockActivity {
        try #require((data ?? self.data).activities.first { $0.description == description })
    }

    @Test func changingAnActivityAppliesToAllItsTimeEntries() throws {
        let checkout = try activity("Checkout API")
        let changed = try data.changingActivity(checkout.id, description: "Payment API", projectID: nil).get()

        let payment = try activity("Payment API", in: changed)
        #expect(payment.projectID == nil)
        #expect(changed.timeEntries.filter { $0.activityID == payment.id }.count
            == data.timeEntries.filter { $0.activityID == checkout.id }.count)
        #expect(!changed.activities.contains { $0.description == "Checkout API" })
    }

    @Test func changingAnActivityIntoAnExistingOneNeedsConfirmationToMerge() throws {
        let support = try activity("Support tickets"), standup = try activity("Team standup") // both @Internal
        #expect(throws: ActivityCollision(existing: support)) {
            try data.changingActivity(standup.id, description: "Support tickets", projectID: support.projectID).get()
        }

        let merged = try data.changingActivity(standup.id, description: "Support tickets", projectID: support.projectID, merging: true).get()
        #expect(merged.activities.count == data.activities.count - 1)
        #expect(merged.timeEntries.count == data.timeEntries.count)
        #expect(!merged.timeEntries.contains { $0.activityID == standup.id })
    }

    @Test func theSameDescriptionOnAnotherProjectIsNoCollision() throws {
        let standup = try activity("Team standup")
        #expect(throws: Never.self) {
            try data.changingActivity(standup.id, description: "Support tickets", projectID: nil).get()
        }
    }

    // MARK: Typing an Activity

    @Test func anActivityIsTypedLikeTheInputLineButStopIsNone() throws {
        let acme = try #require(data.projects.first { $0.name == "Acme" })
        #expect(data.parseActivity("Fix login @acme") == .success(ActivityInput(description: "Fix login", projectID: acme.id)))
        #expect(data.parseActivity("stop") == .failure(.missingDescription))
        #expect(data.parseActivity("Fix @nope") == .failure(.unknownProject("nope")))
    }

    @Test func anActivityKeepsItsArchivedProjectWhileEdited() throws {
        let export = try activity("Data export script")
        let text = data.inputText(for: export)
        #expect(text == "Data export script @Legacy")
        #expect(data.parseActivity(text) == .failure(.unknownProject("Legacy")))
        #expect(data.parseActivity(text, keeping: export.projectID)
            == .success(ActivityInput(description: "Data export script", projectID: export.projectID)))
    }

    // MARK: Project Summary

    @Test func aProjectSummaryEditedByHandIsMarkedEditedAndNoLongerOutdated() throws {
        let outdated = try #require(data.projectSummaries.first { $0.isOutdated })
        let edited = data.settingProjectSummary(day: outdated.day, projectID: outdated.projectID, text: "• Shipped it\n\n- Wrote docs \n")

        let summary = try #require(edited.projectSummaries.first { $0.day == outdated.day && $0.projectID == outdated.projectID })
        #expect(summary.bullets == ["Shipped it", "Wrote docs"])
        #expect(summary.isEdited)
        #expect(!summary.isOutdated)
        #expect(edited.projectSummaries.count == data.projectSummaries.count)
    }

    @Test func aProjectSummaryCanBeWrittenAndClearedByHand() throws {
        let today = Self.at(16, 0, 0)
        let written = data.settingProjectSummary(day: today, projectID: nil, text: "Sorted emails")
        #expect(written.projectSummaries.count == data.projectSummaries.count + 1)
        #expect(written.settingProjectSummary(day: today, projectID: nil, text: " \n").projectSummaries.count == data.projectSummaries.count)
    }

    @Test func savingAProjectSummaryUnchangedDoesNotMarkItEdited() throws {
        let outdated = try #require(data.projectSummaries.first { $0.isOutdated })
        let saved = data.settingProjectSummary(day: outdated.day, projectID: outdated.projectID, text: outdated.bullets.joined(separator: "\n"))
        #expect(saved.projectSummaries == data.projectSummaries)
    }

    @Test func theDefaultSplitIsAFullMinuteInside() throws {
        let checkout = try entry(startingAt: Self.at(15, 13, 0))
        #expect(data.defaultSplit(of: checkout, now: Self.now) == Self.at(15, 14, 15))
        let short = try data.changingTimeEntry(checkout.id, start: Self.at(15, 13, 1), end: Self.at(15, 13, 4), now: Self.now).get()
        #expect(short.defaultSplit(of: try entry(startingAt: Self.at(15, 13, 1), in: short), now: Self.now) == Self.at(15, 13, 2))
    }
}
