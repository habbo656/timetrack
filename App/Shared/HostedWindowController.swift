import AppKit
import SwiftUI

/// A titled window opened on demand from the menu bar; it keeps its content and position while closed.
@MainActor
final class HostedWindowController {
    private let title: String
    private let name: String
    private let content: () -> AnyView
    private var window: NSWindow?

    /// `name` identifies the window's saved position.
    init(title: String, name: String, content: @escaping () -> some View) {
        self.title = title
        self.name = name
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

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: content()))
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        if !window.setFrameUsingName(name) { window.center() }
        window.setFrameAutosaveName(name)
        return window
    }
}
