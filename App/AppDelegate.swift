import AppKit
import KeyboardShortcuts
import SwiftUI
import TimetrackCore
import TimetrackDemoData

/// Holds the app's state and wires the menu bar to the windows.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Everything the app shows, on the real store or, in isolated runs, on one with the demo history.
    private let store: AppStore = {
        let now = LaunchOptions.now
        let book = ProjectBook.openForApp()
        if LaunchOptions.usesIsolatedStore, !LaunchOptions.startsEmpty {
            // Reproducible runs hold the demo history, with the demo running Time Entry unless `--tracking off`.
            let history = DemoData.make(now: now)
            book.seedHistory(LaunchOptions.tracking == false ? history.stoppingTracking(at: now) : history)
        }
        let generator: any SummaryGenerator = switch LaunchOptions.summarize {
        case nil, .model: FoundationModelGenerator()
        case let state?: SimulatedGenerator(state: state)
        }
        let calendar: any CalendarProvider = LaunchOptions.usesIsolatedStore
            ? SimulatedCalendar(events: DemoData.calendarEvents(now: now)) : MacCalendar()
        // Isolated runs send nothing over the network, unless asked to.
        let ollama: any OllamaConnection = LaunchOptions.usesIsolatedStore && LaunchOptions.ollama != .real
            ? SimulatedOllama(state: LaunchOptions.ollama ?? .reachable) : OllamaURLSession()
        return AppStore(projectBook: book, summaryGenerator: generator, ollama: ollama, calendarProvider: calendar)
    }()
    private var data: ProjectDirectory { store.data }
    private var status: MenuBarStatus {
        MenuBarStatus(book: store.projectBook, projects: data.projects, now: LaunchOptions.now,
                      roundingGridMinutes: store.settings.roundingGridMinutes)
    }
    private var menuBar: MenuBarController?
    private lazy var reportWindow = ReportWindowController(store: store)
    private lazy var projects = ProjectsModel(store: store) { [unowned self] in projectsWindow.window }
    private lazy var projectsWindow: HostedWindowController = HostedWindowController(
        title: String(localized: "Projects"), name: "ProjectsWindow", mayClose: { [unowned self] in projects.mayClose() }) {
            [unowned self] in ProjectsView(model: projects)
        }
    private lazy var settingsWindow: HostedWindowController = HostedWindowController(
        title: String(localized: "Settings"), name: SettingsView.windowName) { [unowned self] in
            SettingsView(store: store) { [unowned self] in showIntroduction() }
        }
    private lazy var introduction: IntroductionModel = IntroductionModel(
        store: store,
        openInputLine: { [unowned self] in inputLine.show() },
        // Isolated runs pretend that the user allows them.
        requestNotifications: { [unowned self] in LaunchOptions.usesIsolatedStore ? true : await reminder.askForAuthorization() },
        close: { [unowned self] in introductionWindow.close() })
    private lazy var introductionWindow: HostedWindowController = HostedWindowController(
        title: String(localized: "Introduction"), name: "IntroductionWindow") { [unowned self] in IntroductionView(model: introduction) }
    private lazy var inputLine = InputLineController(
        data: { [unowned self] in data },
        parse: { [unowned self] text in store.parseInputLine(text) },
        suggest: { [unowned self] text in store.suggestions(for: text) },
        running: { [unowned self] in status.running.map { InputLineModel.Running(activity: $0.activity, project: $0.project) } },
        submit: { [unowned self] command in perform(command) })
    private let awayTimeWindow = AwayTimeWindowController()
    /// Names an Activity whose Time Entry was discarded for lasting under a minute, and tells when saving failed.
    private let hint = HintController()
    /// The open Away Time dialog. Until it is answered, starting and stopping only bring it back
    /// to the front, so tracking cannot change under it.
    private var pendingAwayTime: AwayTimeModel?
    /// Inactivity, lock and sleep. Not in isolated runs: their pinned clock does not match the system's idle time.
    private lazy var awayMonitor = AwayMonitor { [unowned self] event in handleSystemEvent(event) }
    /// The no-timer reminder's notifications. Not in isolated runs.
    private lazy var reminder = ReminderNotifier { [unowned self] in inputLine.show() }
    /// Teams calls, while the setting is on. Not in isolated runs.
    private lazy var callMonitor = CallMonitor { [unowned self] event in handleSystemEvent(event) }
    /// Records the heartbeat that the next launch ends a crashed run's Time Entry at. Not in isolated runs.
    private var heartbeatTimer: Timer?
    /// Tells the widgets what to show. Not in isolated runs.
    private lazy var widgets = WidgetUpdater { [unowned self] in
        store.projectBook.widgetSnapshot(calendar: .timetrack, roundingGridMinutes: store.settings.roundingGridMinutes)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Otherwise typing the `---` of a Markdown table into the Export Template turns it into a dash.
        UserDefaults.standard.register(defaults: ["NSAutomaticDashSubstitutionEnabled": false])
        menuBar = MenuBarController(actions: .init(
            status: { [unowned self] in status },
            display: { [unowned self] in store.settings.menuBarDisplay },
            stopTracking: { [unowned self] in perform(.stop) },
            book: { [unowned self] end in book(until: end) },
            openInputLine: { [unowned self] in inputLine.show() },
            openReport: { [unowned self] in reportWindow.show() },
            openProjects: { [unowned self] in projectsWindow.show() },
            openSettings: { [unowned self] in settingsWindow.show() }))
        store.onChange = { [unowned self] in
            menuBar?.refresh()
            if heartbeatTimer != nil { widgets.update() }
        }
        store.projectBook.onDiscard = { [unowned self] discarded in
            hint.show(discarded.shortened.hint, announcing: discarded.hint)
        }
        store.projectBook.onMeetingEnded = { [unowned self] entry, interrupted in
            if let question = MeetingQuestion(entry, interrupted: interrupted) { ask(question) }
        }
        store.onSaveFailure = { [unowned self] message in hint.show(message, for: .seconds(8)) }
        store.requestEdit = { [unowned self] in
            awayMonitor.pollIdleTime()
            guard let pendingAwayTime else { return true }
            awayTimeWindow.show(pendingAwayTime)
            return false
        }
        KeyboardShortcuts.onKeyUp(for: .openInputLine) { [unowned self] in inputLine.toggle() }
        KeyboardShortcuts.onKeyUp(for: .stopTracking) { [unowned self] in perform(.stop) }
        if !LaunchOptions.usesIsolatedStore {
            if !store.projectBook.isIntroductionDue {
                LoginItem.apply(store.projectBook.launchesAtLogin)
            } else if LoginItem.isEnabled {
                // An earlier version registered it, but its store is not here (docs/adr/0013): keep it.
                store.settings.launchesAtLogin = true
            }
            // A Time Entry left running by a crash or shutdown ends at the last heartbeat; the dialog asks about the gap.
            handleSystemEvent { $0.appLaunched() }
            heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.store.projectBook.recordHeartbeat()
                    self?.widgets.update()
                }
            }
            widgets.update()
            awayMonitor.start()
            reminder.start()
            callMonitor.setRunning(store.settings.tracksMeetings)
            store.onTracksMeetingsChanged = { [unowned self] in callMonitor.setRunning(store.projectBook.tracksMeetings) }
            store.onReminderSwitchedOn = { [unowned self] in reminder.requestAuthorization() }
        }

        if let step = LaunchOptions.introduction {
            showIntroduction(at: step)
        } else if store.projectBook.isIntroductionDue {
            showIntroduction()
            do {
                try store.projectBook.introductionShown()
            } catch {
                NSLog("Timetrack: cannot store that the introduction was shown: \(error)")
            }
        }
        if let text = LaunchOptions.submit {
            switch store.parseInputLine(text) {
            case let .success(command): perform(command)
            case let .failure(error): print("--submit refused: \(error)")
            }
        }
        if LaunchOptions.isBooked { store.book(until: store.projectBook.bookingTimes(calendar: .timetrack).first) }
        if LaunchOptions.describeMenuBar, let menuBar {
            print(menuBar.describe())
            exit(0)
        }
        if let state = LaunchOptions.calendar {
            Task {
                await store.simulateCalendar(state)
                showWhatWasAskedFor()
            }
        } else {
            showWhatWasAskedFor()
        }
    }

    /// `--snapshot` or `--meeting`.
    private func showWhatWasAskedFor() {
        if let snapshot = LaunchOptions.snapshot {
            takeSnapshot(window: snapshot.window, path: snapshot.path)
        } else if let meeting = LaunchOptions.meeting {
            askAboutMeetings(meeting)
        }
    }

    /// Asks about unsaved text first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard mayQuitWithOllamaAddress(), mayQuitWithSettingTexts() else { return .terminateCancel }
        // Without a window, the Projects window has no unsaved changes, since closing it asks.
        if let window = projectsWindow.window, window.isVisible || window.isMiniaturized {
            if projects.hasUnsavedChanges { projectsWindow.show() }
            guard projects.mayQuit() else { return .terminateCancel }
        }
        return mayQuitWithSummaryDrafts() && mayQuitWithNewEntry() ? .terminateNow : .terminateCancel
    }

    /// Stores an address typed in Settings, and asks before one that cannot be stored is lost.
    private func mayQuitWithOllamaAddress() -> Bool {
        guard !store.languageModel.storeAddress() else { return true }
        settingsWindow.show()
        return UnsavedChanges.confirmsDiscarding(
            String(localized: "Discard the new address of Ollama?", comment: "Question before quitting"),
            info: String(localized: "“\(store.languageModel.addressText)” is not valid or could not be saved.",
                         comment: "Explains the question before quitting; the value is the address as typed"))
    }

    /// Stores the texts typed in Settings, and asks before one that cannot be stored is lost.
    private func mayQuitWithSettingTexts() -> Bool {
        let texts = [
            (store.summaryPrompt, String(localized: "Save your changes to the Summary Prompt?", comment: "Question before quitting")),
            (store.exportTemplate, String(localized: "Save your changes to the Export Template?", comment: "Question before quitting")),
        ]
        for (text, question) in texts where !text.commit() {
            settingsWindow.show()
            let alert = UnsavedChanges.alert(question, info: String(localized: "Otherwise your changes will be lost."))
            switch UnsavedChanges.answer(alert.runModal()) {
            case .save: guard text.commit() else { return false }
            case .discard: text.discard()
            case .cancel: return false
            }
        }
        return true
    }

    /// Asks before the Activity typed in the Report's popup for a new entry is lost. macOS itself does not quit while one
    /// of the Report's sheets is open.
    private func mayQuitWithNewEntry() -> Bool {
        guard let editor = store.newEntry, editor.hasUnsavedText else { return true }
        reportWindow.show()
        return editor.mayDiscard()
    }

    private func mayQuitWithSummaryDrafts() -> Bool {
        guard store.hasUnsavedSummaries else { return true }
        NSApp.activate(ignoringOtherApps: true)
        let alert = UnsavedChanges.alert(
            String(localized: "Save your changes to Project Summaries?", comment: "Question before quitting"),
            info: store.unsavedSummaryNames.joined(separator: "\n"))
        switch UnsavedChanges.answer(alert.runModal()) {
        case .save: return store.saveSummaryDrafts()
        case .discard: return true
        case .cancel: return false
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // A quit or shutdown while tracking is asked about at the next launch, from this moment on.
        if heartbeatTimer != nil {
            store.projectBook.recordHeartbeat()
            widgets.updateForQuitting()
        }
    }

    /// A click on a widget.
    func application(_ application: NSApplication, open urls: [URL]) {
        switch urls.last.flatMap(WidgetLink.init(url:)) {
        case .inputLine: inputLine.show()
        case .today: reportWindow.showToday()
        case nil: break
        }
    }

    /// For the main menu, shown while a window is open.
    func openSettings() {
        settingsWindow.show()
    }

    @discardableResult
    private func showIntroduction(at step: IntroductionModel.Step = .welcome) -> NSWindow {
        introduction.restart(at: step)
        if !LaunchOptions.usesIsolatedStore {
            Task { introduction.notifications = await reminder.permission() }
        }
        return introductionWindow.show()
    }

    private func perform(_ command: InputLineCommand) {
        awayMonitor.pollIdleTime()
        if let pendingAwayTime {
            awayTimeWindow.show(pendingAwayTime)
            return
        }
        switch command {
        case .stop: store.stopTracking()
        case let .start(description, projectID): store.start(description: description, projectID: projectID)
        }
    }

    /// Books the running Time Entry; `nil` removes its booking. A question about Away Time comes first.
    private func book(until end: Date?) {
        if store.requestEdit() { store.book(until: end) }
    }

    // MARK: Away Time

    private func handleSystemEvent(_ event: (ProjectBook) -> Void) {
        store.handleSystemEvent(event)
        menuBar?.refresh()
        showPendingAwayTime()
        remindIfDue()
    }

    /// Shows the no-timer reminder when the core says it is due; checked after each polled input.
    private func remindIfDue() {
        guard heartbeatTimer != nil, store.projectBook.isNoTimerReminderDue else { return }
        store.projectBook.noTimerReminderShown()
        Task {
            // The first reminder asks for permission, unless the introduction did; meanwhile the user may have started.
            guard await reminder.askForAuthorization(), store.projectBook.isReminderOn,
                  store.projectBook.runningTimeEntry == nil, pendingAwayTime == nil else { return }
            reminder.post()
        }
    }

    /// Shows the Away Time dialog once the user is back from Away Time that needs an answer. One already open shows
    /// the current Away Time, which grows when the user leaves again without answering.
    @discardableResult
    private func showPendingAwayTime(choice: AwayTimeModel.Choice = .lastActivity, newActivityText: String = "") -> NSWindow? {
        guard let awayTime = store.projectBook.pendingAwayTime else { return nil }
        if let pendingAwayTime {
            if pendingAwayTime.awayTime != awayTime { pendingAwayTime.awayTime = awayTime }
            return nil
        }
        let model = AwayTimeModel(store: store, awayTime: awayTime, choice: choice, newActivityText: newActivityText) {
            [unowned self] assignment, thenTracking in
            // The user may just be back from leaving again: then the dialog shows a longer Away Time than the one answered.
            let answered = pendingAwayTime?.awayTime
            awayMonitor.pollIdleTime()
            if let current = store.projectBook.pendingAwayTime, current != answered {
                NSSound.beep()
                return
            }
            guard store.resolveAwayTime(assignment, thenTracking: thenTracking) else { return }
            menuBar?.refresh()
            pendingAwayTime = nil
            awayTimeWindow.close()
        }
        pendingAwayTime = model
        return awayTimeWindow.show(model)
    }

    // MARK: Meetings

    @discardableResult
    private func ask(_ question: MeetingQuestion) -> NSPanel {
        inputLine.ask(question, events: { [unowned self] in
            // The Report, which keeps them up to date, may be closed.
            store.calendarSync.refresh()
            return store.meetingEvents(during: question.meeting)
        }, text: MeetingQuestion.prefix + LaunchOptions.inputText, parse: store.parseMeeting, suggest: store.meetingSuggestions,
                      assign: { [unowned self] in store.assignMeeting(question.meeting.id, to: $0) }) {
            [unowned self] command, event in
            guard case let .start(description, projectID) = command else { return }
            store.nameMeeting(question.meeting.id, description: description, projectID: projectID, event: event)
        }
    }

    /// Simulated meetings (`--meeting`), asked about one after the other.
    @discardableResult
    private func askAboutMeetings(_ meetings: LaunchOptions.Meeting) -> NSPanel? {
        store.simulateMeetings(meetings).map(ask).last
    }

    /// For the `away-time` snapshot: the screen locked 25 minutes ago (never before the running Time Entry's
    /// first minute) and unlocks now, as system events on the pinned clock. With `--away-cause crash`, the app's
    /// last heartbeat was then and it launches again now.
    private func simulateAwayTime(choice: AwayTimeModel.Choice, newActivityText: String) -> NSWindow? {
        let book = store.projectBook
        guard let running = book.runningTimeEntry else { return nil }
        let now = LaunchOptions.now
        let lockedAt = max(now.addingTimeInterval(-25 * 60), running.start.addingTimeInterval(60))
        let crashes = LaunchOptions.awayCause == "crash"
        store.handleSystemEvent { book in
            book.clock = { lockedAt }
            crashes ? book.recordHeartbeat() : book.screenLocked()
            book.clock = { LaunchOptions.now }
            crashes ? book.appLaunched() : book.screenUnlocked()
        }
        return showPendingAwayTime(choice: choice, newActivityText: newActivityText)
    }

    private func takeSnapshot(window name: String, path: String) {
        if name == "report-editor" {
            reportWindow.show()
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                await DebugSnapshot.typeText(in: reportWindow.editorWindow)
                DebugSnapshot.capture(reportWindow.editorWindow?.contentView?.superview, to: path)
            }
            return
        }
        let view: NSView? = switch name {
        case "report": reportWindow.show()?.contentView?.superview
        case "projects": projectsWindow.show().contentView?.superview
        case "settings": settingsWindow.show().contentView?.superview
        case "introduction": showIntroduction(at: LaunchOptions.introduction ?? .welcome).contentView?.superview
        case "menubar": menuBar?.statusItem.button
        case "menu-header": DebugSnapshot.host(MenuBarHeader(status: status))
        case "discard-hint": showDiscardHint()
        case "widgets": DebugSnapshot.host(WidgetGallery())
        case "input-line": inputLine.show(text: LaunchOptions.inputText).contentView?.superview
        case "meeting":
            askAboutMeetings(LaunchOptions.meeting ?? .ended)?.contentView?.superview
        case "away-time":
            simulateAwayTime(choice: LaunchOptions.awayChoice ?? .lastActivity, newActivityText: LaunchOptions.inputText)?
                .contentView?.superview
        default: nil
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            if name == "away-time" {
                await DebugSnapshot.typeText(in: view?.window)
            }
            // Settings' dialogs for Target Hours and the Overtime Balance are sheets.
            let sheet = name == "settings" ? view?.window?.attachedSheet?.contentView?.superview : nil
            DebugSnapshot.capture(sheet ?? view, to: path)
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
        return hint.visiblePanel?.contentView?.superview
    }
}
