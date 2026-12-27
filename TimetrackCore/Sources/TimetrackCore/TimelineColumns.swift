import Foundation

/// The horizontal place of a block in its Day's column of the Timeline.
public struct TimelineColumn: Hashable, Sendable {
    /// From the left, starting at 0.
    public let index: Int
    /// How many of the `count` columns the block covers.
    public let span: Int
    public let count: Int

    public init(index: Int, span: Int = 1, count: Int) {
        self.index = index
        self.span = span
        self.count = count
    }

    /// Side by side what would cover each other, as Outlook does (ticket #97); a block that overlaps no other keeps the
    /// full width. `extents` are the blocks' vertical extents as drawn, in the order in which they go from left to right.
    public static func sideBySide(_ extents: [ClosedRange<Double>]) -> [TimelineColumn] {
        var result = extents.map { _ in TimelineColumn(index: 0, count: 1) }
        for cluster in clusters(extents) where cluster.count > 1 {
            var columns: [[Int]] = []
            for block in cluster {
                if let free = columns.firstIndex(where: { !$0.contains { overlap(extents[$0], extents[block]) } }) {
                    columns[free].append(block)
                } else {
                    columns.append([block])
                }
            }
            for (index, column) in columns.enumerated() {
                for block in column {
                    // Up to the next column with something beside it.
                    let end = columns[(index + 1)...].firstIndex { $0.contains { overlap(extents[$0], extents[block]) } }
                    result[block] = TimelineColumn(index: index, span: (end ?? columns.count) - index, count: columns.count)
                }
            }
        }
        return result
    }

    /// Touching is not overlapping.
    private static func overlap(_ a: ClosedRange<Double>, _ b: ClosedRange<Double>) -> Bool {
        a.lowerBound < b.upperBound && b.lowerBound < a.upperBound
    }

    /// The indices of the blocks that overlap directly or through others, each cluster in the given order.
    private static func clusters(_ extents: [ClosedRange<Double>]) -> [[Int]] {
        var clusters: [[Int]] = [], end = -Double.infinity
        for block in extents.indices.sorted(by: { (extents[$0].lowerBound, $0) < (extents[$1].lowerBound, $1) }) {
            if extents[block].lowerBound < end {
                clusters[clusters.count - 1].append(block)
            } else {
                clusters.append([block])
            }
            end = max(end, extents[block].upperBound)
        }
        return clusters.map { $0.sorted() }
    }
}

extension Calendar {
    /// The clock hours a block covers in the Timeline: `clockRange`, but at least `minimum` hours, so that a short Time
    /// Entry stays readable and clickable. Such a block goes up where it would reach beyond the end of the Day.
    public func blockRange(from start: Date, to end: Date, on day: Date, minimum: Double) -> ClosedRange<Double> {
        let hours = clockRange(from: start, to: end, on: day)
        let top = min(hours.lowerBound, 24 - minimum)
        return top...max(hours.upperBound, top + minimum)
    }
}
