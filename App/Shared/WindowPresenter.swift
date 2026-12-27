import AppKit

/// Shows the app's titled windows (Report, Projects, Settings, introduction) in front of all apps. While one of them is
/// open or minimized, Timetrack is a regular app, so that Stage Manager, the Dock and ⌘-Tab list it; with the last one
/// closed it is a menu-bar-only app again (docs/adr/0003).
@MainActor
final class WindowPresenter {
    static let shared = WindowPresenter()

    private var openWindows: Set<NSWindow> = []

    private init() {
        // A window still counts as visible while it closes, so the open ones are tracked here.
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] notification in
            let closing = (notification.object as? NSWindow).map(ObjectIdentifier.init)
            MainActor.assumeIsolated { self?.windowWillClose(closing) }
        }
    }

    func show(_ window: NSWindow) {
        openWindows.insert(window)
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        bringToFront(window)
        // The new activation policy takes effect only after this event; activating before may be ignored.
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window, openWindows.contains(window), !NSApp.isActive else { return }
            bringToFront(window)
        }
    }

    /// Not `activate()`: since macOS 14 that is a mere request, which macOS declines here, leaving the window without focus.
    private func bringToFront(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    private func windowWillClose(_ closing: ObjectIdentifier?) {
        guard let window = openWindows.first(where: { ObjectIdentifier($0) == closing }) else { return }
        openWindows.remove(window)
        if openWindows.isEmpty { NSApp.setActivationPolicy(.accessory) }
    }
}
