import AppKit
import KeyboardShortcuts
import SwiftUI
import TimetrackCore
import TimetrackMockData

/// Holds the prototype's mock state and wires the menu bar to the windows.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The prototype's mock state; starting and stopping from the menu or the input line change it.
    private let store: PrototypeStore = {
        let data = MockData.make(now: LaunchOptions.now)
        return PrototypeStore(data: LaunchOptions.tracking == false ? data.stoppingTracking(at: LaunchOptions.now) : data,
                              projectBook: ProjectBook.openForApp())
    }()
    private var data: MockDataSet {
        get { store.data }
        set { store.data = newValue }
    }
    private var status: MenuBarStatus {
        MenuBarStatus(data: data, now: LaunchOptions.now, roundingGridMinutes: store.settings.roundingGridMinutes)
    }
    private var menuBar: MenuBarController?
    private lazy var reportWindow = ReportWindowController(store: store)
    private lazy var projectsWindow = HostedWindowController(
        title: String(localized: "Projects"), name: "ProjectsWindow") { [store] in ProjectsView(store: store) }
    private lazy var settingsWindow = HostedWindowController(
        title: String(localized: "Settings"), name: "SettingsWindow") { [store] in SettingsView(store: store) }
    private lazy var inputLine = InputLineController(
        data: { [unowned self] in data },
        submit: { [unowned self] command in perform(command) })
    private let awayTimeWindow = AwayTimeWindowController()
    /// The open Away Time dialog. Until it is answered, starting and stopping only bring it back
    /// to the front, so tracking cannot change under it.
    private var pendingAwayTime: AwayTimeModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBar = MenuBarController(actions: .init(
            status: { [unowned self] in status },
            display: { [unowned self] in store.settings.menuBarDisplay },
            setTracking: { [unowned self] isTracking in setTracking(isTracking) },
            openInputLine: { [unowned self] in inputLine.show() },
            openReport: { [unowned self] in reportWindow.show() },
            openProjects: { [unowned self] in projectsWindow.show() },
            openSettings: { [unowned self] in settingsWindow.show() },
            canSimulateAwayTime: { [unowned self] in awayTimeSimulation != nil },
            simulateAwayTime: { [unowned self] in simulateAwayTime() }))
        store.onChange = { [unowned self] in menuBar?.refresh() }
        store.requestEdit = { [unowned self] in
            guard let pendingAwayTime else { return true }
            awayTimeWindow.show(pendingAwayTime)
            return false
        }
        KeyboardShortcuts.onKeyUp(for: .openInputLine) { [unowned self] in inputLine.toggle() }
        KeyboardShortcuts.onKeyUp(for: .stopTracking) { [unowned self] in setTracking(false) }

        if LaunchOptions.describeMenuBar, let menuBar {
            print(menuBar.describe())
            exit(0)
        }
        if let snapshot = LaunchOptions.snapshot {
            takeSnapshot(window: snapshot.window, path: snapshot.path)
        }
    }

    private func perform(_ command: InputLineCommand) {
        if let pendingAwayTime {
            awayTimeWindow.show(pendingAwayTime)
            return
        }
        switch command {
        case .stop:
            data = data.stoppingTracking(at: LaunchOptions.now)
        case let .start(description, projectID):
            data = data.startingActivity(description: description, projectID: projectID, at: LaunchOptions.now)
        }
    }

    /// The prototype's tracking toggle resumes the most recently used Activity.
    private func setTracking(_ isTracking: Bool) {
        if let pendingAwayTime {
            awayTimeWindow.show(pendingAwayTime)
        } else if !isTracking {
            perform(.stop)
        } else if data.runningTimeEntry == nil, let last = data.activitySuggestions(for: "").first {
            perform(.start(description: last.description, projectID: last.projectID))
        }
    }

    // MARK: Away Time

    /// The prototype's Away Time: tracking stopped 25 minutes ago (never before the running Time Entry
    /// started) and the user returns now. `nil` while nothing runs or it started too recently.
    private var awayTimeSimulation: (data: MockDataSet, awayTime: MockAwayTime)? {
        let now = LaunchOptions.now
        guard pendingAwayTime == nil, let running = data.runningTimeEntry else { return nil }
        let start = max(now.addingTimeInterval(-25 * 60), running.start.addingTimeInterval(60))
        guard start < now else { return nil }
        return data.simulatingAwayTime(from: start, returningAt: now)
    }

    @discardableResult
    private func simulateAwayTime(choice: AwayTimeModel.Choice = .lastActivity, newActivityText: String = "") -> NSWindow? {
        guard let (away, awayTime) = awayTimeSimulation else { return nil }
        data = away
        let model = AwayTimeModel(data: { [store] in store.data }, awayTime: awayTime, choice: choice, newActivityText: newActivityText) {
            [unowned self] assignment, thenTracking in
            data = data.resolvingAwayTime(awayTime, assigningTo: assignment, thenTracking: thenTracking)
            pendingAwayTime = nil
            awayTimeWindow.close()
        }
        pendingAwayTime = model
        return awayTimeWindow.show(model)
    }

    private func takeSnapshot(window name: String, path: String) {
        if name == "report-editor" {
            reportWindow.show()
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                DebugSnapshot.capture(reportWindow.editorWindow?.contentView?.superview, to: path)
            }
            return
        }
        let view: NSView? = switch name {
        case "report": reportWindow.show()?.contentView?.superview
        case "projects": projectsWindow.show().contentView?.superview
        case "settings": settingsWindow.show().contentView?.superview
        case "menubar": menuBar?.statusItem.button
        case "menu-header": DebugSnapshot.host(MenuBarHeader(status: status))
        case "input-line": inputLine.show(text: LaunchOptions.inputText).contentView?.superview
        case "away-time":
            simulateAwayTime(choice: LaunchOptions.awayChoice ?? .lastActivity, newActivityText: LaunchOptions.inputText)?
                .contentView?.superview
        default: nil
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            DebugSnapshot.capture(view, to: path)
        }
    }
}
