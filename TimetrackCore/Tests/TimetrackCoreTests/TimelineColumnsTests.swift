import Foundation
import Testing
import TimetrackCore

/// Blocks side by side in the Timeline (ticket #97).
@MainActor
struct TimelineColumnsTests {
    let full = TimelineColumn(index: 0, count: 1)

    @Test func blocksThatDoNotOverlapKeepTheFullWidth() {
        #expect(TimelineColumn.sideBySide([]).isEmpty)
        #expect(TimelineColumn.sideBySide([8...9, 9...10, 11...12]) == [full, full, full])
    }

    @Test func overlappingBlocksAreSideBySideInTheGivenOrder() {
        #expect(TimelineColumn.sideBySide([8...10, 10...10.4, 10.1...12, 12...13])
            == [full, .init(index: 0, count: 2), .init(index: 1, count: 2), full])
        // As in the hour the clocks repeat: the later one is higher up.
        #expect(TimelineColumn.sideBySide([2.5...3, 2...2.75]) == [.init(index: 0, count: 2), .init(index: 1, count: 2)])
    }

    @Test func aColumnIsUsedAgainBelowABlock() {
        #expect(TimelineColumn.sideBySide([8...8.4, 8.2...8.6, 8.4...8.8, 8.6...9])
            == [.init(index: 0, count: 2), .init(index: 1, count: 2), .init(index: 0, count: 2), .init(index: 1, count: 2)])
    }

    @Test func aBlockCoversTheFreeColumnsBesideIt() {
        // The last one overlaps only the second one, the third column is free there.
        #expect(TimelineColumn.sideBySide([8...8.4, 8.1...10, 8.2...8.6, 9...10])
            == [.init(index: 0, count: 3), .init(index: 1, count: 3), .init(index: 2, count: 3), .init(index: 0, count: 3)])
        #expect(TimelineColumn.sideBySide([8...9, 8.1...8.4, 8.2...8.5, 8.8...9.5])
            == [.init(index: 0, count: 3), .init(index: 1, count: 3), .init(index: 2, count: 3), .init(index: 1, span: 2, count: 3)])
    }

    /// One-minute Time Entries in a row, with blocks of 22 minutes: no two cover each other.
    @Test func manyShortBlocksNeverCoverEachOther() {
        let extents = (0..<60).map { Double($0) / 60...Double($0 + 22) / 60 }
        let columns = TimelineColumn.sideBySide(extents)
        for a in extents.indices {
            #expect(columns[a].span >= 1 && columns[a].index + columns[a].span <= columns[a].count)
            for b in extents.indices where a < b && extents[b].lowerBound < extents[a].upperBound {
                let first = columns[a], second = columns[b]
                #expect(first.count == second.count)
                #expect(first.index + first.span <= second.index || second.index + second.span <= first.index)
            }
        }
    }

    @Test func aBlockHasAMinimumHeightWithinTheDay() {
        let calendar = ClockHoursTests.calendar("Europe/Berlin"), day = ClockHoursTests.day(2026, 12, 17, in: calendar)
        func range(_ start: Double, _ end: Double) -> ClosedRange<Double> {
            calendar.blockRange(from: day.addingTimeInterval(start * 3600), to: day.addingTimeInterval(end * 3600), on: day, minimum: 0.5)
        }
        #expect(range(9, 11) == 9...11)
        #expect(range(9, 9.25) == 9...9.5)
        #expect(range(23.75, 24) == 23.5...24)
        #expect(range(23.25, 24) == 23.25...24)
    }
}
