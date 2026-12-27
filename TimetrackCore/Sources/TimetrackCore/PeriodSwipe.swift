import Foundation

/// Turns scroll events over the Report's calendar into steps to the previous or next period: one per swipe or per
/// succession of wheel notches.
public struct PeriodSwipe {
    /// A scroll event without AppKit.
    public struct Event {
        public enum Phase {
            /// Fingers on a trackpad or Magic Mouse.
            case began, changed, ended
            /// After the fingers have left the surface.
            case momentum
            /// A notch of an ordinary mouse's wheel.
            case wheel
        }

        var phase: Phase
        var x: Double
        var y: Double
        /// In seconds, from any origin.
        var time: TimeInterval

        /// Negative deltas move the content to the left or up, so "Natural scrolling" is already applied.
        public init(_ phase: Phase, x: Double = 0, y: Double = 0, time: TimeInterval = 0) {
            self.phase = phase
            self.x = x
            self.y = y
            self.time = time
        }
    }

    /// The horizontal distance, in points, that makes a swipe.
    private static let threshold = 40.0

    /// The vertical distance, in points, after which a mostly vertical gesture has no effect any more.
    private static let directionThreshold = 10.0

    /// Without a wheel notch for this long, in seconds, the next one is a new step.
    private static let wheelPause: TimeInterval = 0.3

    /// The distance the fingers moved since they touched the surface; `nil` when the rest of the gesture has no effect.
    private var travel: (x: Double, y: Double)?

    private var lastNotch: TimeInterval?

    public init() {}

    /// 1 for the next period, -1 for the previous one, `nil` for none.
    public mutating func step(for event: Event) -> Int? {
        switch event.phase {
        case .began:
            travel = (0, 0)
            return swipe(by: event)
        case .changed:
            return swipe(by: event)
        case .ended, .momentum:
            travel = nil
            return nil
        case .wheel:
            // Vertical notches count too: the wheel may tilt slightly while scrolling.
            defer { lastNotch = event.time }
            guard abs(event.x) > abs(event.y) else { return nil }
            if let lastNotch, event.time - lastNotch < Self.wheelPause { return nil }
            return Self.direction(event.x)
        }
    }

    /// For an event outside the calendar or during a drag: the rest of its gesture has no effect either.
    public mutating func ignore(_ event: Event) {
        // Wheel notches must still extend their succession.
        _ = step(for: event)
        travel = nil
    }

    private mutating func swipe(by event: Event) -> Int? {
        guard var travel else { return nil }
        travel.x += event.x
        travel.y += event.y
        let isHorizontal = abs(travel.x) > abs(travel.y)
        if !isHorizontal, abs(travel.y) >= Self.directionThreshold {
            self.travel = nil
            return nil
        }
        guard isHorizontal, abs(travel.x) >= Self.threshold else {
            self.travel = travel
            return nil
        }
        self.travel = nil
        return Self.direction(travel.x)
    }

    private static func direction(_ x: Double) -> Int { x < 0 ? 1 : -1 }
}
