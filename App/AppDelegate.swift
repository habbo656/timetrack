import AppKit
import KeyboardShortcuts
import SwiftUI
import TimetrackMockData

/// Holds the prototype's mock state and wires the menu bar to the windows.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The prototype's mock state; starting and stopping from the menu or the input line change it.
    private var data: MockDataSet = {
        let data = MockData.make(now: LaunchOptions.now)
        return LaunchOptions.tracking == false ? data.stoppingTracking(at: LaunchOptions.now) : data
    }()
    private var menuBar: MenuBarController?
    private lazy var reportWindow = ReportWindowController { [unowned self] in data }
    private lazy var inputLine = InputLineController(
        data: { [unowned self] in data },
        submit: { [unowned self] command in perform(command) })

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBar = MenuBarController(actions: .init(
            status: { [unowned self] in MenuBarStatus(data: data, now: LaunchOptions.now) },
            setTracking: { [unowned self] isTracking in setTracking(isTracking) },
            openInputLine: { [unowned self] in inputLine.show() },
            openReport: { [unowned self] in reportWindow.show() }))
        KeyboardShortcuts.onKeyUp(for: .openInputLine) { [unowned self] in inputLine.toggle() }

        if LaunchOptions.describeMenuBar, let menuBar {
            print(menuBar.describe())
            exit(0)
        }
        if let snapshot = LaunchOptions.snapshot {
            takeSnapshot(window: snapshot.window, path: snapshot.path)
        }
    }

    private func perform(_ command: InputLineCommand) {
        switch command {
        case .stop:
            data = data.stoppingTracking(at: LaunchOptions.now)
        case let .start(description, projectID):
            data = data.startingActivity(description: description, projectID: projectID, at: LaunchOptions.now)
        }
        menuBar?.refresh()
    }

    /// The prototype's tracking toggle resumes the most recently used Activity.
    private func setTracking(_ isTracking: Bool) {
        if !isTracking {
            perform(.stop)
        } else if data.runningTimeEntry == nil, let last = data.activitySuggestions(for: "").first {
            perform(.start(description: last.description, projectID: last.projectID))
        }
    }

    private func takeSnapshot(window name: String, path: String) {
        let view: NSView? = switch name {
        case "report": reportWindow.show()?.contentView?.superview
        case "menubar": menuBar?.statusItem.button
        case "menu-header": DebugSnapshot.host(MenuBarHeader(status: MenuBarStatus(data: data, now: LaunchOptions.now)))
        case "input-line": inputLine.show(text: LaunchOptions.inputText).contentView?.superview
        default: nil
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            DebugSnapshot.capture(view, to: path)
        }
    }
}
