import AppKit

/// Owns the menu bar status item. An `NSStatusItem` (rather than SwiftUI's `MenuBarExtra`) is used
/// because the spec needs a tooltip on the icon.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "timer", accessibilityDescription: "Timetrack")

        let menu = NSMenu()
        menu.addItem(withTitle: "Quit Timetrack", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }
}
