import AppKit
import SwiftUI
import TimetrackCore

extension View {
    /// Calls `perform` with 1 or -1 for a horizontal swipe over this view to the next or previous period.
    func onPeriodSwipe(isEnabled: Bool, perform: @escaping (Int) -> Void) -> some View {
        background { PeriodSwipeView(isEnabled: isEnabled, perform: perform) }
    }
}

/// Watches the window's scroll events: the Timeline's scroll view would keep them from a view around it. The events
/// still reach it, so vertical scrolling stays as it is.
private struct PeriodSwipeView: NSViewRepresentable {
    let isEnabled: Bool
    let perform: (Int) -> Void

    func makeNSView(context: Context) -> SwipeMonitorView { SwipeMonitorView() }

    func updateNSView(_ view: SwipeMonitorView, context: Context) {
        view.isEnabled = isEnabled
        view.perform = perform
    }
}

private final class SwipeMonitorView: NSView {
    var isEnabled = true
    var perform: ((Int) -> Void)?
    private var swipe = PeriodSwipe()
    private var monitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }
    }

    private func handle(_ event: NSEvent) {
        guard let window, event.window === window, let scroll = PeriodSwipe.Event(event) else { return }
        let isOverCalendar = bounds.contains(convert(event.locationInWindow, from: nil))
        // A pressed button means a drag, also one that has not moved yet.
        let isDragging = NSEvent.pressedMouseButtons != 0
        guard isEnabled, isOverCalendar, !isDragging, window.attachedSheet == nil else { return swipe.ignore(scroll) }
        if let step = swipe.step(for: scroll) { perform?(step) }
    }
}

private extension PeriodSwipe.Event {
    /// `nil` for fingers that only rest on the surface.
    init?(_ event: NSEvent) {
        let phase: Phase
        if !event.momentumPhase.isEmpty {
            phase = .momentum
        } else if event.phase.isEmpty {
            phase = .wheel
        } else if event.phase.contains(.began) {
            phase = .began
        } else if event.phase.contains(.changed) {
            phase = .changed
        } else if !event.phase.isDisjoint(with: [.ended, .cancelled]) {
            phase = .ended
        } else {
            return nil
        }
        self.init(phase, x: event.scrollingDeltaX, y: event.scrollingDeltaY, time: event.timestamp)
    }
}
