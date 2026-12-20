import AppKit
import TimetrackMockData

/// Owns the menu bar status item. An `NSStatusItem` (rather than SwiftUI's `MenuBarExtra`) is used
/// because the spec needs a tooltip on the icon.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let mockData = MockData.make(now: LaunchOptions.now)
    private lazy var reportWindow = ReportWindowController(data: mockData)

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "timer", accessibilityDescription: String(localized: "Timetrack"))

        // Minimal menu; the full menu arrives with #7.
        let menu = NSMenu()
        let report = menu.addItem(withTitle: String(localized: "Open Report…"), action: #selector(openReport), keyEquivalent: "r")
        report.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Quit Timetrack"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item

        if let snapshot = LaunchOptions.snapshot {
            takeSnapshot(window: snapshot.window, path: snapshot.path)
        }
    }

    private func takeSnapshot(window name: String, path: String) {
        let window: NSWindow? = switch name {
        case "report": reportWindow.show()
        default: nil
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            DebugSnapshot.capture(window, to: path)
        }
    }

    @objc private func openReport() {
        reportWindow.show()
    }
}
