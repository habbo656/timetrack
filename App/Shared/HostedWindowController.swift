import AppKit
import SwiftUI

/// Asks before the user closes it. AppKit asks the window itself, since it has no delegate.
private final class HostedWindow: NSWindow {
    var mayClose: () -> Bool = { true }

    @objc func windowShouldClose(_ sender: NSWindow) -> Bool { mayClose() }
}

/// A titled window opened on demand from the menu bar; it keeps its content and position while closed.
@MainActor
final class HostedWindowController {
    private let title: String
    private let name: String
    private let content: () -> AnyView
    private let mayClose: () -> Bool
    private(set) var window: NSWindow?

    /// `name` identifies the window's saved position. `mayClose` is asked when the user closes the window; `close()` does
    /// not ask.
    init(title: String, name: String, mayClose: @escaping () -> Bool = { true }, content: @escaping () -> some View) {
        self.title = title
        self.name = name
        self.mayClose = mayClose
        self.content = { AnyView(content()) }
    }

    @discardableResult
    func show() -> NSWindow {
        let window = window ?? makeWindow()
        self.window = window
        WindowPresenter.shared.show(window)
        return window
    }

    func close() {
        window?.close()
    }

    /// Not private for the tests, which do not show it.
    func makeWindow() -> NSWindow {
        let window = HostedWindow(contentViewController: NSHostingController(rootView: content()))
        window.mayClose = mayClose
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        if !window.setFrameUsingName(name) { window.center() }
        window.setFrameAutosaveName(name)
        return window
    }
}
