import AppKit
import KeyboardShortcuts
import SwiftUI
import TimetrackCore
import TimetrackMockData

/// Holds the prototype's mock state and wires the menu bar to the windows.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Projects and tracking (real), the Report's history (mock until #21).
    private let store: PrototypeStore = {
        let now = LaunchOptions.now
        let book = ProjectBook.openForApp()
        var data = MockData.make(now: now)
        if LaunchOptions.usesIsolatedStore {
            // Reproducible runs hold the mock history, with the mock running Time Entry unless `--tracking off`.
            if LaunchOptions.tracking == false {
                data = data.stoppingTracking(at: now)
            }
            book.seedHistory(data)
        } else {
            // The real running Time Entry, if any, replaces the mock one in the Report.
            data = data.stoppingTracking(at: now)
            if let running = book.runningTimeEntry, let activity = running.activity {
                data = data.startingActivity(description: activity.descriptionText, projectID: activity.project?.id, at: running.start)
            }
        }
        return PrototypeStore(data: data, projectBook: book)
    }()
    private var data: MockDataSet {
        get { store.data }
        set { store.data = newValue }
    }
    private var status: MenuBarStatus {
        MenuBarStatus(book: store.projectBook, projects: data.projects, now: LaunchOptions.now,
                      roundingGridMinutes: store.settings.roundingGridMinutes)
    }
    private var menuBar: MenuBarController?
    private lazy var reportWindow = ReportWindowController(store: store)
    private lazy var projectsWindow = HostedWindowController(
        title: String(localized: "Projects"), name: "ProjectsWindow") { [store] in ProjectsView(store: store) }
    private lazy var settingsWindow = HostedWindowController(
        title: String(localized: "Settings"), name: "SettingsWindow") { [store] in SettingsView(store: store) }
    private lazy var inputLine = InputLineController(
        data: { [unowned self] in data },
        parse: { [unowned self] text in store.parseInputLine(text) },
        suggest: { [unowned self] text in store.suggestions(for: text) },
        running: { [unowned self] in status.running.map { InputLineModel.Running(activity: $0.activity, project: $0.project) } },
        submit: { [unowned self] command in perform(command) })
    private let awayTimeWindow = AwayTimeWindowController()
    /// Names an Activity whose Time Entry was discarded for lasting under a minute.
    private let discardHint = DiscardHintController()
    /// The open Away Time dialog. Until it is answered, starting and stopping only bring it back
    /// to the front, so tracking cannot change under it.
    private var pendingAwayTime: AwayTimeModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBar = MenuBarController(actions: .init(
            status: { [unowned self] in status },
            display: { [unowned self] in store.settings.menuBarDisplay },
            stopTracking: { [unowned self] in perform(.stop) },
            openInputLine: { [unowned self] in inputLine.show() },
            openReport: { [unowned self] in reportWindow.show() },
            openProjects: { [unowned self] in projectsWindow.show() },
            openSettings: { [unowned self] in settingsWindow.show() },
            canSimulateAwayTime: { [unowned self] in awayTimeSimulation != nil },
            simulateAwayTime: { [unowned self] in simulateAwayTime() }))
        store.onChange = { [unowned self] in menuBar?.refresh() }
        store.projectBook.onDiscard = { [unowned self] discarded in discardHint.show(discarded.hint) }
        store.requestEdit = { [unowned self] in
            guard let pendingAwayTime else { return true }
            awayTimeWindow.show(pendingAwayTime)
            return false
        }
        KeyboardShortcuts.onKeyUp(for: .openInputLine) { [unowned self] in inputLine.toggle() }
        KeyboardShortcuts.onKeyUp(for: .stopTracking) { [unowned self] in perform(.stop) }

        if let text = LaunchOptions.submit {
            switch store.parseInputLine(text) {
            case let .success(command): perform(command)
            case let .failure(error): print("--submit refused: \(error)")
            }
        }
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
        case .stop: store.stopTracking()
        case let .start(description, projectID): store.start(description: description, projectID: projectID)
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
            followMockTracking()
            menuBar?.refresh()
            pendingAwayTime = nil
            awayTimeWindow.close()
        }
        pendingAwayTime = model
        return awayTimeWindow.show(model)
    }

    /// The simulated Away Time is resolved on mock data (until #18); real tracking follows what tracks there.
    private func followMockTracking() {
        guard let entry = data.runningTimeEntry, let activity = data.activity(entry.activityID) else {
            try? store.projectBook.stopTracking()
            return
        }
        try? store.projectBook.start(activity.description, project: activity.projectID.flatMap(store.projectBook.project))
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
        case "discard-hint": showDiscardHint()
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

    /// Starts the `--input-text` Activity (default "Fix login") and stops it within the same pinned minute,
    /// so its Time Entry is discarded and the hint shows; another Activity discarded just before shows a first hint.
    private func showDiscardHint() -> NSView? {
        let text = LaunchOptions.inputText.isEmpty ? "Fix login" : LaunchOptions.inputText
        // A first discard shows the hint; the second replaces it while it is still visible,
        // as when the user keeps typing Activities (a crash once came from exactly this).
        for activity in ["Discarded first", text] {
            if case let .success(command) = store.parseInputLine(activity) {
                perform(command)
            }
        }
        perform(.stop)
        return discardHint.visiblePanel?.contentView?.superview
    }
}
