import AppKit
import CoreGraphics
import TimetrackCore

/// Translates macOS signals into TimetrackCore's Away Time events (spec #5, "App layer"): polls the system
/// idle time for the last user input, and observes screen lock and unlock and sleep and wake.
@MainActor
final class AwayMonitor {
    /// How often the idle time is polled. The Time Entry still ends at the last input; this only delays
    /// noticing inactivity and the return from it.
    static let pollInterval: TimeInterval = 15

    private let send: ((ProjectBook) -> Void) -> Void
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var timer: Timer?

    /// `send` passes an event to the core and handles its outcome.
    init(send: @escaping ((ProjectBook) -> Void) -> Void) {
        self.send = send
    }

    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.willSleepNotification) { $0.systemWillSleep() }
        observe(workspace, NSWorkspace.didWakeNotification) { $0.systemDidWake() }
        let distributed = DistributedNotificationCenter.default()
        observe(distributed, Notification.Name("com.apple.screenIsLocked")) { $0.screenLocked() }
        observe(distributed, Notification.Name("com.apple.screenIsUnlocked")) { $0.screenUnlocked() }
        timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollIdleTime() }
        }
    }

    /// Also called before the user starts or stops tracking, so a return from inactivity is noticed first.
    func pollIdleTime() {
        guard timer != nil else { return }
        // Any input event type: keyboard, mouse, trackpad.
        guard let anyInput = CGEventType(rawValue: ~0) else { return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        let lastInput = Date.now.addingTimeInterval(-idle)
        send { $0.userInputObserved(lastInputAt: lastInput) }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ event: @escaping @MainActor @Sendable (ProjectBook) -> Void) {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.send(event) }
        }
        observers.append((center, observer))
    }
}
