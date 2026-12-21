import AppKit
import SwiftUI

/// Opens the Report window on demand. A menu-bar-only app has no main window, so the window is
/// managed from AppKit and the app is activated to bring it to the front.
@MainActor
final class ReportWindowController {
    private var window: NSWindow?
    private let store: PrototypeStore

    init(store: PrototypeStore) {
        self.store = store
    }

    /// The open sheet or popup, for the `report-editor` snapshot.
    var editorWindow: NSWindow? { window?.attachedSheet ?? window?.childWindows?.first }

    @discardableResult
    func show() -> NSWindow? {
        // Already open: keep the period, open editors and drafts.
        if let window, window.isVisible || window.isMiniaturized {
            store.refresh()
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return window
        }
        // Rebuilt on every opening so the running Time Entry reflects the moment of opening.
        let content = NSHostingController(rootView: ReportView(store: store, openedAt: LaunchOptions.now))

        if let window {
            window.contentViewController = content
        } else {
            let window = NSWindow(contentViewController: content)
            window.title = String(localized: "Report", comment: "Report window title")
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 1200, height: 760))
            window.isReleasedWhenClosed = false
            if !window.setFrameUsingName("ReportWindow") { window.center() }
            window.setFrameAutosaveName("ReportWindow")
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        return window
    }
}
