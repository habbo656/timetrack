import KeyboardShortcuts
import SwiftUI
import TimetrackCore

/// All settings of spec #5, stored in TimetrackCore through AppStore.
struct SettingsView: View {
    enum Tab: String, CaseIterable {
        case general, tracking, calendar, report, export, hours

        var title: LocalizedStringKey {
            switch self {
            case .general: "General"
            case .tracking: "Time Tracking"
            case .calendar: "Calendar"
            case .report: "Report"
            case .export: "Export"
            case .hours: "Working Hours"
            }
        }
    }

    /// Names the window's saved position.
    static let windowName = "SettingsWindow"

    static func isWindow(of notification: Notification) -> Bool {
        (notification.object as? NSWindow)?.frameAutosaveName == windowName
    }

    @Bindable var store: AppStore
    let showIntroduction: () -> Void
    @State private var tab = LaunchOptions.settingsTab ?? .general

    var body: some View {
        // A segmented picker as in the Report; a TabView's tab bar cannot be checked in snapshots.
        VStack(spacing: 0) {
            Picker("Settings", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(10)
            Divider()
            Group {
                switch tab {
                case .general: general
                case .tracking: tracking
                case .calendar: CalendarSettings(store: store)
                case .report: report
                case .export: ExportSettings(store: store)
                case .hours: WorkingHoursSettings(store: store)
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 560, height: 560)
    }

    private var general: some View {
        Form {
            Section("Keyboard Shortcuts") {
                shortcut("Open Input Line", .openInputLine)
                shortcut("Stop Tracking", .stopTracking)
            }
            Section {
                Picker("Menu Bar Shows", selection: $store.settings.menuBarDisplay) {
                    ForEach(AppSettings.MenuBarDisplay.allCases, id: \.self) { Text(verbatim: $0.title).tag($0) }
                }
                Toggle("Launch at login", isOn: $store.settings.launchesAtLogin)
            } footer: {
                if store.settings.launchesAtLogin, !LaunchOptions.usesIsolatedStore, LoginItem.needsApproval {
                    HStack {
                        footer("Allow Timetrack under Login Items in System Settings to launch it at login.")
                        Button("Open Login Items") { LoginItem.openSystemSettings() }
                    }
                }
            }
            Section {
                LabeledContent("Introduction") { Button("Show Again", action: showIntroduction) }
                LabeledContent("Version") { Text(verbatim: Self.version).textSelection(.enabled) }
            }
        }
    }

    @ViewBuilder
    private func shortcut(_ title: LocalizedStringKey, _ name: KeyboardShortcuts.Name) -> some View {
        LabeledContent(title) { ShortcutRecorder(name: name) }
        if let notice = GlobalShortcuts.shared.notice(for: name) {
            NoticeLabel(text: notice)
        }
    }

    /// Version and build number, e.g. "0.2.0 (57)"; "0.0.0 (0)" in a local build.
    private static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return "\(version) (\(build))"
    }

    private var tracking: some View {
        Form {
            Section {
                MinutesRow("Stop tracking when inactive for", $store.settings.inactivityMinutes, in: 1...120)
                MinutesRow("Assign Away Time without asking if shorter than", $store.settings.shortAwayMinutes, in: 0...60)
            } footer: {
                footer("Short Away Time after a lock or sleep goes to the last Activity.")
            }
            Section("Reminder") {
                Toggle("Remind me when nothing is tracked", isOn: $store.settings.isReminderOn)
                Group {
                    MinutesRow("First reminder after", $store.settings.reminderDelayMinutes, in: 1...120)
                    MinutesRow("Repeat every", $store.settings.reminderIntervalMinutes, in: 5...240, step: 5)
                }
                .disabled(!store.settings.isReminderOn)
            }
            Section {
                Toggle("Track Microsoft Teams meetings", isOn: $store.settings.tracksMeetings)
            } header: {
                Text("Meetings")
            } footer: {
                footer("Timetrack notices a meeting when Teams uses the microphone. It never listens, and does not notice Teams in the browser.")
            }
        }
    }

    private var report: some View {
        Form {
            Section {
                Picker("Round durations to", selection: $store.settings.roundingGridMinutes) {
                    ForEach(ProjectBook.roundingGrids, id: \.self) { Text("\($0) min").tag($0) }
                }
                Toggle("Show weekend", isOn: $store.settings.showsWeekend)
                if store.calendarSync.isConnected {
                    Toggle("Show calendar events", isOn: $store.settings.showsCalendarEvents)
                }
            } footer: {
                footer("Rounded per Project and Day. Activities and Time Entries stay exact.")
            }
            Section {
                MinutesRow("Fill gaps shorter than", $store.settings.gapLimitMinutes, in: 1...240)
            } footer: {
                footer("“Fill Gaps” in the Report leaves longer gaps, such as the lunch break.")
            }
            Section("Project Summaries") {
                Toggle("Summarize with AI", isOn: $store.summarizesWithModel)
                LanguageModelRows(settings: store.languageModel)
                    .disabled(!store.summarizesWithModel)
                Picker("Language", selection: $store.summaryLanguage) {
                    ForEach(SummaryLanguage.allCases, id: \.self) { language in
                        switch language {
                        case .english: Text("English").tag(language)
                        case .german: Text("German").tag(language)
                        }
                    }
                }
                LongTextRow("Summary Prompt", text: store.summaryPrompt, default: ProjectBook.defaultSummaryPrompt)
                    .disabled(!store.summarizesWithModel)
            }
        }
    }

    private func footer(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Target Hours and the Overtime Balance's start.
private struct WorkingHoursSettings: View {
    let store: AppStore

    var body: some View {
        Form {
            TargetHoursSection(store: store)
            OvertimeBalanceSection(store: store)
        }
    }
}

/// A text of several lines that can be reset to its default. It is stored when the user leaves the editor.
struct LongTextRow: View {
    let title: LocalizedStringKey
    @Bindable var text: SettingText
    let defaultText: String
    let font: Font
    @Environment(\.isEnabled) private var isEnabled
    @FocusState private var isFocused: Bool

    init(_ title: LocalizedStringKey, text: SettingText, default defaultText: String, font: Font = .body) {
        self.title = title
        self.text = text
        self.defaultText = defaultText
        self.font = font
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).foregroundStyle(isEnabled ? .primary : .tertiary)
                Spacer()
                Button("Reset to Default") {
                    text.text = defaultText
                    text.commit()
                }
                .disabled(text.text == defaultText)
            }
            // A disabled TextEditor does not dim its text by itself.
            TextEditor(text: $text.text)
                .focused($isFocused)
                .commitsWhenLeft(isFocused) { text.commit() }
                // Another tab of the Settings.
                .onDisappear { text.commit() }
                .font(font)
                .foregroundStyle(isEnabled ? .primary : .tertiary)
                .scrollContentBackground(.hidden)
                .padding(4)
                .frame(height: 230)
                .background(.background, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.separator))
            if text.hasFailed {
                HStack {
                    NoticeLabel(text: String(localized: "Your changes are not saved yet.", comment: "Notice under a text in Settings after saving failed"))
                    Spacer()
                    Button("Try Again") { text.commit() }
                    Button("Discard") { text.discard() }
                }
            }
        }
    }
}

extension View {
    /// Runs `commit` when the user leaves this text field of the Settings: for another control, for another window of the app
    /// or by closing the Settings. Not for another app, which may be where the text is copied from.
    func commitsWhenLeft(_ isFocused: Bool, _ commit: @escaping () -> Void) -> some View {
        onChange(of: isFocused) { if !isFocused { commit() } }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
                if isFocused, !SettingsView.isWindow(of: notification) { commit() }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
                if isFocused, SettingsView.isWindow(of: notification) { commit() }
            }
    }
}

/// A number of minutes with a stepper.
private struct MinutesRow: View {
    let title: LocalizedStringKey
    @Binding var minutes: Int
    let range: ClosedRange<Int>
    let step: Int

    init(_ title: LocalizedStringKey, _ minutes: Binding<Int>, in range: ClosedRange<Int>, step: Int = 1) {
        self.title = title
        _minutes = minutes
        self.range = range
        self.step = step
    }

    var body: some View {
        LabeledContent(title) {
            Text("\(minutes) min").monospacedDigit()
            Stepper(title, value: $minutes, in: range, step: step).labelsHidden()
        }
    }
}
