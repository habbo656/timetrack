import Foundation
import TimetrackCore

/// Command-line options, used by the agent's UI feedback loop (see docs/agents/snapshots.md).
enum LaunchOptions {
    /// `--now 2026-12-16T15:00:00` pins the app clock for demo data and views; otherwise the real time.
    /// Cut to the minute, like every stored Time Entry (spec #5).
    static var now: Date { now(pinnedTo: value(after: "--now"), present: .now) }

    /// A value that cannot be read counts as `present`.
    static func now(pinnedTo value: String?, present: Date) -> Date {
        let pinned = value.flatMap { date($0, options: [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]) }
        return Date(timeIntervalSinceReferenceDate: ((pinned ?? present).timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }

    /// `--report-date 2026-12-30` opens the Report at that Day instead of today.
    static var reportDate: Date? {
        value(after: "--report-date").flatMap { date($0, options: [.withFullDate, .withDashSeparatorInDate]) }
    }

    /// `--report-period day|week|month` opens the Report in that period instead of the default Week.
    static var reportPeriod: ReportPeriod? {
        value(after: "--report-period").flatMap(ReportPeriod.init(argument:))
    }

    /// `--activities expanded` opens the Report's list with the Activities of all cards expanded.
    static var expandsActivities: Bool { value(after: "--activities") == "expanded" }

    /// `--tracking on|off` starts with the demo Time Entry running (default) or stopped.
    static var tracking: Bool? {
        switch value(after: "--tracking") {
        case "on": true
        case "off": false
        default: nil
        }
    }

    /// `--menu-bar-display icon|duration|total` starts with that menu bar display instead of the icon only.
    static var menuBarDisplay: AppSettings.MenuBarDisplay? {
        value(after: "--menu-bar-display").flatMap(AppSettings.MenuBarDisplay.init(rawValue:))
    }

    /// `--introduction welcome|projects|start|meetings|tips` opens the introduction at that step, in an isolated run. Its store is empty,
    /// as for a new user, unless `--tracking on|off` asks for the demo Projects and history.
    static var introduction: IntroductionModel.Step? {
        value(after: "--introduction").flatMap(IntroductionModel.Step.init(rawValue:))
    }

    /// An isolated run without the demo Projects and history.
    static var startsEmpty: Bool { introduction != nil && tracking == nil }

    /// `--project new|<name>` pre-selects that Project, for the `projects` snapshot.
    static var project: String? { value(after: "--project") }

    /// `--settings-tab general|tracking|calendar|report|export|hours` opens Settings on that tab.
    static var settingsTab: SettingsView.Tab? {
        value(after: "--settings-tab").flatMap(SettingsView.Tab.init(rawValue:))
    }

    /// `--shortcut-conflict input-source|other` pretends that macOS uses the shortcut of the Input Line itself, to switch the
    /// input source or for something else. Only in isolated runs.
    static var shortcutConflict: SystemShortcuts.Conflict? {
        guard usesIsolatedStore else { return nil }
        return switch value(after: "--shortcut-conflict") {
        case "input-source": .inputSource
        case "other": .other
        default: nil
        }
    }

    enum TargetHoursSnapshot: String { case planned, change, edit }

    /// `--target-hours planned|change|edit` plans a change of the Target Hours in Settings; `change` also opens the dialog
    /// for new ones (valid from a month ago), `edit` the one for the planned change. Only in isolated runs.
    static var targetHours: TargetHoursSnapshot? {
        usesIsolatedStore ? value(after: "--target-hours").flatMap(TargetHoursSnapshot.init(rawValue:)) : nil
    }

    enum OvertimeBalanceSnapshot: String { case set, change }

    /// `--overtime-balance set|change` sets the Overtime Balance to −3:15 a month ago when Settings opens; `change` also
    /// opens the dialog, with `--input-text` as its balance. Only in isolated runs.
    static var overtimeBalance: OvertimeBalanceSnapshot? {
        usesIsolatedStore ? value(after: "--overtime-balance").flatMap(OvertimeBalanceSnapshot.init(rawValue:)) : nil
    }

    /// `--away-choice last|new|existing|discard` pre-selects the Away Time option, for the `away-time` snapshot.
    static var awayChoice: AwayTimeModel.Choice? {
        value(after: "--away-choice").flatMap(AwayTimeModel.Choice.init(rawValue:))
    }

    /// `--away-cause lock|crash` makes the `away-time` snapshot follow a screen lock (default) or a crash:
    /// the app's last heartbeat 25 minutes ago and a launch now.
    static var awayCause: String? { value(after: "--away-cause") }

    enum Meeting: String { case ended, several }

    /// `--meeting ended|several` simulates one or two Teams meetings that just ended and asks about them.
    /// Only in isolated runs.
    static var meeting: Meeting? { usesIsolatedStore ? value(after: "--meeting").flatMap(Meeting.init(rawValue:)) : nil }

    /// `--calendar connected|denied|update|no-calendar` connects a simulated calendar in that state;
    /// `update`: macOS has to ask again; `no-calendar`: connecting fails. Only in isolated runs, whose calendar is always simulated.
    static var calendar: SimulatedCalendar.State? {
        usesIsolatedStore ? value(after: "--calendar").flatMap(SimulatedCalendar.State.init(rawValue:)) : nil
    }

    /// `--report-editor edit|running|create|split|activity|overlap|fill-gaps|day-off|days-off|plan|take-over` opens that editor in the Report
    /// (`overlap`: an edit refused for overlapping; `fill-gaps`: the preview of filling gaps; `day-off`: a new Day Off on the
    /// Report's Day; `days-off`: the latest period; `plan`: today's Planned Entry or event that `--input-text`
    /// names, otherwise the first; `take-over`: taking that one over), for the `report-editor` snapshot. Only in isolated runs: `overlap` applies its edit.
    static var reportEditor: String? { usesIsolatedStore ? value(after: "--report-editor") : nil }

    /// `--summarize model|available|preparing|off|ineligible|failing` presses "Summarize" when the Report opens, with
    /// the real language model (`model`) or a simulated one in that state. Only in isolated runs: its texts must not reach the user's store.
    static var summarize: SimulatedGenerator.State? {
        usesIsolatedStore ? value(after: "--summarize").flatMap(SimulatedGenerator.State.init(rawValue:)) : nil
    }

    /// `--ollama reachable|cloud|no-models|unreachable|real` selects Ollama for Project Summaries, simulated in that state
    /// (`cloud`: with a cloud model selected) or the real one. Only in isolated runs.
    static var ollama: SimulatedOllama.State? {
        usesIsolatedStore ? value(after: "--ollama").flatMap(SimulatedOllama.State.init(rawValue:)) : nil
    }

    /// Applies `--ollama` with `--ollama-address <address>` and `--ollama-model <name>`, which replace the default address and
    /// the simulated model.
    @MainActor
    static func selectOllama(in summarizer: Summarizer) {
        guard let ollama else { return }
        let model: String? = switch ollama {
        case .reachable, .unreachable: SimulatedOllama.localModel
        case .cloud: SimulatedOllama.cloudModel
        case .noModels, .real: nil
        }
        try? summarizer.setLanguageModelSource(.ollama)
        try? summarizer.setOllamaModel(value(after: "--ollama-model") ?? model)
        if let address = value(after: "--ollama-address").flatMap(OllamaAddress.init) { try? summarizer.setOllamaAddress(address) }
    }

    /// `--summarize-with-ai on|off` sets "Summarize with AI". Only in isolated runs.
    static var summarizesWithModel: Bool? {
        guard usesIsolatedStore else { return nil }
        return switch value(after: "--summarize-with-ai") {
        case "on": true
        case "off": false
        default: nil
        }
    }

    /// `--export-template "<text>"` replaces the Export Template. Only in isolated runs.
    static var exportTemplate: String? { usesIsolatedStore ? value(after: "--export-template") : nil }

    /// `--input-text "Fix @ac"` pre-fills the input line (`input-line` snapshot), the new Activity
    /// field of the Away Time dialog (`away-time`), the Report's editor (`report-editor`) or the balance in Settings
    /// (`--overtime-balance change`).
    static var inputText: String {
        value(after: "--input-text") ?? ""
    }

    /// `--type-text "@be"` types that at the end of the text field of the `report-editor` or `away-time` snapshot, which opens
    /// the list of Projects.
    static var typeText: String? { value(after: "--type-text") }

    /// `--submit "Fix login @Acme"` submits that text to the Input Line at launch, as if typed and
    /// confirmed with Enter (e.g. `--submit stop`); before a snapshot or `--describe-menubar`. Only in isolated runs.
    static var submit: String? { usesIsolatedStore ? value(after: "--submit") : nil }

    /// `--booked on` books the running Time Entry until the next half hour. Only in isolated runs.
    static var isBooked: Bool { usesIsolatedStore && value(after: "--booked") == "on" }

    /// Snapshot, `--describe-menubar`, `--introduction` and `--now` runs use an in-memory store seeded with the demo
    /// Projects: reproducible, and the user's store is never read or written (docs/adr/0006).
    static var usesIsolatedStore: Bool {
        snapshot != nil || describeMenuBar || value(after: "--now") != nil || introduction != nil
    }

    /// `--describe-menubar` prints icon, title, tooltip and menu as text and quits.
    static var describeMenuBar: Bool {
        arguments.contains("--describe-menubar")
    }

    /// `--snapshot <window> <png-path>`: render the named window into a PNG and quit. `-` writes it to the standard output,
    /// since the sandboxed app can create files only in its container.
    static var snapshot: (window: String, path: String)? {
        guard let window = value(after: "--snapshot"), let path = value(after: "--snapshot", offset: 2) else { return nil }
        return (window, path)
    }

    /// The app tests always are an isolated run at a pinned time, so they can never reach the user's store or login items.
    private static var arguments: [String] {
        #if APP_TESTS
        ["--now", "2026-12-16T15:00:00"]
        #else
        ProcessInfo.processInfo.arguments
        #endif
    }

    private static func date(_ text: String, options: ISO8601DateFormatter.Options) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = options
        formatter.timeZone = .current
        return formatter.date(from: text)
    }

    private static func value(after flag: String, offset: Int = 1) -> String? {
        let args = arguments
        guard let index = args.firstIndex(of: flag), args.count > index + offset else { return nil }
        return args[index + offset]
    }
}
