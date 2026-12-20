import AppKit
import SwiftUI
import TimetrackMockData

/// Holds the prototype's mock state and wires the menu bar to the windows.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let mockData = MockData.make(now: LaunchOptions.now)
    /// When the user stopped tracking in the prototype; `nil` while the mock Time Entry runs.
    private var stoppedAt: Date? = LaunchOptions.tracking == false ? LaunchOptions.now : nil
    private var menuBar: MenuBarController?
    private lazy var reportWindow = ReportWindowController { [unowned self] in data }

    private var data: MockDataSet {
        stoppedAt.map { mockData.stoppingTracking(at: $0) } ?? mockData
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBar = MenuBarController(actions: .init(
            status: { [unowned self] in MenuBarStatus(data: data, now: LaunchOptions.now) },
            setTracking: { [unowned self] isTracking in stoppedAt = isTracking ? nil : LaunchOptions.now },
            openReport: { [unowned self] in reportWindow.show() }))

        if LaunchOptions.describeMenuBar, let menuBar {
            print(menuBar.describe())
            exit(0)
        }
        if let snapshot = LaunchOptions.snapshot {
            takeSnapshot(window: snapshot.window, path: snapshot.path)
        }
    }

    private func takeSnapshot(window name: String, path: String) {
        let view: NSView? = switch name {
        case "report": reportWindow.show()?.contentView?.superview
        case "menubar": menuBar?.statusItem.button
        case "menu-header": DebugSnapshot.host(MenuBarHeader(status: MenuBarStatus(data: data, now: LaunchOptions.now)))
        default: nil
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            DebugSnapshot.capture(view, to: path)
        }
    }
}
