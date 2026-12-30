import Foundation
import Testing
@testable import TimetrackCore

/// How events of macOS become Calendar Events (#3). Reading them needs the user's permission: docs/manual-test-plan.md, 4b.
struct MacCalendarTests {
    private let nine = Date(timeIntervalSince1970: 1_797_494_400)

    private func event(_ itemID: String, _ title: String? = "Daily", at start: Date, occurrence: Date?) -> CalendarEvent {
        CalendarEvent(itemID: itemID, title: title, start: start, end: start + 1800, occurrence: occurrence)
    }

    @Test func occurrencesAreEventsOfTheirOwnInOneSeries() {
        let today = event("A", at: nine, occurrence: nine), tomorrow = event("A", at: nine + 86400, occurrence: nine + 86400)
        #expect(today.id != tomorrow.id)
        #expect(today.seriesID == "A")
        #expect(tomorrow.seriesID == "A")
    }

    @Test func aMovedOccurrenceStaysTheSameEvent() {
        let before = event("A", at: nine, occurrence: nine), after = event("A/RID=819187200", at: nine + 7200, occurrence: nine)
        #expect(after.id == before.id)
        #expect(after.seriesID == before.seriesID)
        #expect(after.start == nine + 7200)
    }

    @Test func aMovedSingleEventStaysTheSame() {
        let before = event("B", at: nine, occurrence: nil), after = event("B", at: nine + 7200, occurrence: nil)
        #expect(before.id == after.id)
        #expect(before.seriesID == nil)
    }

    @Test func titlesAreOneLineAndNeverEmpty() {
        #expect(event("B", " Sprint\n review ", at: nine, occurrence: nil).title == "Sprint review")
        #expect(event("B", " ", at: nine, occurrence: nil).title == "Untitled event")
        #expect(event("B", nil, at: nine, occurrence: nil).title == "Untitled event")
    }
}
