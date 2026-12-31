import AppKit
import SwiftUI

/// Undoes with the store's undo manager. The window handles the menu's Undo itself: SwiftUI replaces the window's delegate,
/// so `windowWillReturnUndoManager` is not asked, and `NSWindow` keeps the menu item disabled for another undo manager.
final class ReportWindow: NSWindow {
    var reportUndoManager: UndoManager?
    override var undoManager: UndoManager? { reportUndoManager ?? super.undoManager }

    /// Typing in a text field is undone first.
    private var activeUndoManager: UndoManager? {
        if let text = firstResponder as? NSText, let manager = text.undoManager, manager.canUndo { return manager }
        return undoManager
    }

    /// The popup for a new entry, while it is open.
    var newEntry: () -> ReportEditorModel? = { nil }

    /// A click beside the popup would close it and also do what it does elsewhere, such as closing the Report. With a typed
    /// Activity, it only asks.
    override func sendEvent(_ event: NSEvent) {
        if [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type), let editor = newEntry(), editor.hasUnsavedText {
            if editor.mayDiscard() { editor.close() }
            return
        }
        super.sendEvent(event)
    }

    override func becomeKey() {
        super.becomeKey()
        newEntry()?.reopenPopup()
    }

    @objc func undo(_ sender: Any?) {
        activeUndoManager?.undo()
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard menuItem.action == #selector(undo) else { return super.validateMenuItem(menuItem) }
        guard let manager = activeUndoManager else { return false }
        menuItem.title = manager.undoMenuItemTitle
        return manager.canUndo
    }
}

/// Opens the Report window on demand. A menu-bar-only app has no main window, so the window is
/// managed from AppKit and shown through `WindowPresenter`.
@MainActor
final class ReportWindowController {
    private var window: NSWindow?
    private let store: AppStore
    /// Refreshes the Calendar Events while the Report is open.
    private var calendarTimer: Timer?

    init(store: AppStore) {
        self.store = store
    }

    /// The open sheet or popup, for the `report-editor` snapshot.
    var editorWindow: NSWindow? { window?.attachedSheet ?? window?.childWindows?.first }

    /// Opens the Report's Day at today, also when the Report shows another period.
    func showToday() {
        show()
        store.showTodayInReport()
    }

    @discardableResult
    func show() -> NSWindow? {
        refreshCalendarWhileOpen()
        // Already open: keep the period, open editors and drafts.
        if let window, window.isVisible || window.isMiniaturized {
            store.refresh()
            WindowPresenter.shared.show(window)
            return window
        }
        // Rebuilt on every opening so the running Time Entry reflects the moment of opening.
        let content = NSHostingController(rootView: ReportView(store: store, openedAt: LaunchOptions.now))

        if let window {
            window.contentViewController = content
        } else {
            let window = ReportWindow(contentViewController: content)
            window.reportUndoManager = store.undoManager
            window.newEntry = { [store] in store.newEntry }
            window.title = String(localized: "Report", comment: "Report window title")
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 1200, height: 760))
            window.isReleasedWhenClosed = false
            if !window.setFrameUsingName("ReportWindow") { window.center() }
            window.setFrameAutosaveName("ReportWindow")
            self.window = window
        }
        if let window { WindowPresenter.shared.show(window) }
        return window
    }

    private func refreshCalendarWhileOpen() {
        store.calendarSync.refresh()
        calendarTimer = calendarTimer ?? Timer.scheduledTimer(withTimeInterval: 5 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshCalendarIfOpen() }
        }
    }

    private func refreshCalendarIfOpen() {
        guard let window, window.isVisible || window.isMiniaturized else {
            calendarTimer?.invalidate()
            calendarTimer = nil
            return
        }
        store.calendarSync.refresh()
    }
}
