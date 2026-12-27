import Foundation
import Testing
import TimetrackCore

/// Swiping the Report to the previous or next period (ticket #70). Negative horizontal deltas move the content to the
/// left, which macOS sends for fingers to the left with "Natural scrolling" on and to the right with it off.
struct PeriodSwipeTests {
    /// The steps of a gesture whose fingers move by `deltas` between touching and leaving the surface.
    func steps(_ deltas: [(x: Double, y: Double)], in swipe: inout PeriodSwipe) -> [Int] {
        var steps = [swipe.step(for: .init(.began))]
        for delta in deltas { steps.append(swipe.step(for: .init(.changed, x: delta.x, y: delta.y))) }
        steps.append(swipe.step(for: .init(.ended)))
        return steps.compactMap(\.self)
    }

    @Test func aSwipeMovesByOnePeriodHoweverLongItIs() {
        var swipe = PeriodSwipe()
        #expect(steps(Array(repeating: (-20, 0), count: 50), in: &swipe) == [1])
        #expect(steps(Array(repeating: (20, 0), count: 50), in: &swipe) == [-1])
    }

    @Test func aShortSwipeDoesNothing() {
        var swipe = PeriodSwipe()
        #expect(steps([(-5, 0), (-5, 0)], in: &swipe) == [])
        #expect(steps([(-5, 0), (-5, 0)], in: &swipe) == [], "Swipes do not add up")
    }

    @Test func verticalScrollingThatDriftsSidewaysDoesNothing() {
        var swipe = PeriodSwipe()
        #expect(steps(Array(repeating: (-3, 20), count: 100), in: &swipe) == [])
        #expect(steps([(-2, 30)] + Array(repeating: (-20, 0), count: 10), in: &swipe) == [], "The start decides the direction")
    }

    @Test func aSwipeMayDriftVertically() {
        var swipe = PeriodSwipe()
        #expect(steps(Array(repeating: (-20, 6), count: 10), in: &swipe) == [1])
    }

    @Test func momentumMovesNoFurther() {
        var swipe = PeriodSwipe()
        #expect(steps([(-60, 0)], in: &swipe) == [1])
        #expect(swipe.step(for: .init(.momentum, x: -300)) == nil)
        #expect(steps([(-10, 0)], in: &swipe) == [])
        #expect(swipe.step(for: .init(.momentum, x: -300)) == nil, "Momentum does not complete a short swipe")
    }

    /// The steps of mouse wheel notches at the given seconds.
    func wheelSteps(_ notches: [(time: TimeInterval, x: Double, y: Double)], in swipe: inout PeriodSwipe) -> [Int] {
        notches.compactMap { swipe.step(for: .init(.wheel, x: $0.x, y: $0.y, time: $0.time)) }
    }

    @Test func wheelNotchesInQuickSuccessionAreOneStep() {
        var swipe = PeriodSwipe()
        // Longer in total than the pause that ends the succession.
        #expect(wheelSteps((0..<20).map { (10 + Double($0) * 0.1, -1, 0) }, in: &swipe) == [1])
        #expect(wheelSteps([(13, -1, 0), (14, 1, 0)], in: &swipe) == [1, -1], "A pause allows the next step")
    }

    @Test func aVerticalWheelDoesNothing() {
        var swipe = PeriodSwipe()
        #expect(wheelSteps([(10, 0, -3), (11, 0, 3)], in: &swipe) == [])
        #expect(wheelSteps([(20, 0, -3), (20.1, -1, 0), (20.2, 0, -3)], in: &swipe) == [], "The wheel tilts while scrolling")
    }

    @Test func anIgnoredSwipeHasNoEffectToItsEnd() {
        var swipe = PeriodSwipe()
        // A drag in the calendar ends while the fingers still swipe.
        #expect(swipe.step(for: .init(.began)) == nil)
        swipe.ignore(.init(.changed, x: -20))
        #expect(swipe.step(for: .init(.changed, x: -100)) == nil)
        #expect(swipe.step(for: .init(.ended)) == nil)
        #expect(steps([(-60, 0)], in: &swipe) == [1])

        swipe.ignore(.init(.wheel, x: -1, time: 10))
        #expect(wheelSteps([(10.1, -1, 0), (11, -1, 0)], in: &swipe) == [1])
    }
}
