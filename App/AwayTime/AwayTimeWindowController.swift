import AppKit
import SwiftUI
import TimetrackMockData

/// Shows the Away Time dialog in front of all apps. It has no close button and ignores Esc and ⌘W:
/// it stays open until the user applies an answer.
@MainActor
final class AwayTimeWindowController {
    private var window: NSWindow?

    @discardableResult
    func show(_ model: AwayTimeModel) -> NSWindow {
        let window = window ?? makeWindow()
        self.window = window
        window.contentViewController = NSHostingController(rootView: AwayTimeView(model: model))
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        return window
    }

    func close() {
        window?.orderOut(nil)
        window?.contentViewController = nil
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.title = String(localized: "Away Time", comment: "Away Time dialog title")
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        return window
    }
}
