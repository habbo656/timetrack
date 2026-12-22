import Foundation
import Testing
import TimetrackMockData

/// The prototype's Project Summary editing on mock data.
struct ProjectSummaryEditingTests {
    let data = MockData.make(now: MockDataTests.date(2026, 12, 16, 15, 0))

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
        let today = MockDataTests.date(2026, 12, 16, 0, 0)
        let written = data.settingProjectSummary(day: today, projectID: nil, text: "Sorted emails")
        #expect(written.projectSummaries.count == data.projectSummaries.count + 1)
        #expect(written.settingProjectSummary(day: today, projectID: nil, text: " \n").projectSummaries.count == data.projectSummaries.count)
    }

    @Test func savingAProjectSummaryUnchangedDoesNotMarkItEdited() throws {
        let outdated = try #require(data.projectSummaries.first { $0.isOutdated })
        let saved = data.settingProjectSummary(day: outdated.day, projectID: outdated.projectID, text: outdated.bullets.joined(separator: "\n"))
        #expect(saved.projectSummaries == data.projectSummaries)
    }
}
