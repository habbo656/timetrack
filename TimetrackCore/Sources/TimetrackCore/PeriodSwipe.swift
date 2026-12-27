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

    /// The horizontal way, in points, that makes a swipe.
    private static let threshold = 40.0

    /// The way, in points, after which a gesture counts as horizontal or vertical for good.
    private static let directionThreshold = 10.0

    /// Without a wheel notch for this long, in seconds, the next one is a new step.
    private static let wheelPause: TimeInterval = 0.3

    /// The way of the fingers since they touched the surface; `nil` when the rest of the gesture has no effect.
    private var way: (x: Double, y: Double)?

    private var lastNotch: TimeInterval?

    public init() {}

    /// 1 for the next period, -1 for the previous one, `nil` for none.
    public mutating func step(for event: Event) -> Int? {
        switch event.phase {
        case .began:
            way = (0, 0)
            return swipe(by: event)
        case .changed:
            return swipe(by: event)
        case .ended, .momentum:
            way = nil
            return nil
        case .wheel:
            guard abs(event.x) > abs(event.y) else { return nil }
            defer { lastNotch = event.time }
            if let lastNotch, event.time - lastNotch < Self.wheelPause { return nil }
            return Self.direction(event.x)
        }
    }

    /// For an event outside the calendar or during a drag: the rest of its gesture has no effect either.
    public mutating func ignore(_ event: Event) {
        _ = step(for: event)
        way = nil
    }

    private mutating func swipe(by event: Event) -> Int? {
        guard var way else { return nil }
        way.x += event.x
        way.y += event.y
        let isHorizontal = abs(way.x) > abs(way.y)
        if !isHorizontal, abs(way.y) >= Self.directionThreshold {
            self.way = nil
            return nil
        }
        guard isHorizontal, abs(way.x) >= Self.threshold else {
            self.way = way
            return nil
        }
        self.way = nil
        return Self.direction(way.x)
    }

    private static func direction(_ x: Double) -> Int { x < 0 ? 1 : -1 }
}
