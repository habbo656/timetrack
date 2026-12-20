import AppKit
import SwiftUI
import TimetrackMockData

/// Opens the Report window on demand. A menu-bar-only app has no main window, so the window is
/// managed from AppKit and the app is activated to bring it to the front.
@MainActor
final class ReportWindowController {
    private var window: NSWindow?
    /// Read on every opening, so the window reflects the prototype's current mock state.
    private let data: () -> MockDataSet

    init(data: @escaping () -> MockDataSet) {
        self.data = data
    }

    @discardableResult
    func show() -> NSWindow? {
        // Rebuilt on every opening so the running Time Entry reflects the moment of opening.
        let model = ReportPrototypeModel(data: data(), openedAt: LaunchOptions.now)
        let content = NSHostingController(rootView: ReportView(model: model))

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
