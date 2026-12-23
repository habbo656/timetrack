import KeyboardShortcuts
import SwiftUI
import TimetrackCore
import TimetrackMockData

/// All settings of spec #5, stored in TimetrackCore through PrototypeStore.
struct SettingsView: View {
    enum Tab: String, CaseIterable {
        case general, tracking, report, export, hours

        var title: LocalizedStringKey {
            switch self {
            case .general: "General"
            case .tracking: "Time Tracking"
            case .report: "Report"
            case .export: "Export"
            case .hours: "Working Hours"
            }
        }
    }

    @Bindable var store: PrototypeStore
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
                LabeledContent("Open Input Line") { KeyboardShortcuts.Recorder(for: .openInputLine) }
                LabeledContent("Stop Tracking") { KeyboardShortcuts.Recorder(for: .stopTracking) }
            }
            Section {
                Picker("Menu Bar Shows", selection: $store.settings.menuBarDisplay) {
                    ForEach(MockSettings.MenuBarDisplay.allCases, id: \.self) { Text(verbatim: $0.title).tag($0) }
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
                LabeledContent("Version") { Text(verbatim: Self.version).textSelection(.enabled) }
            }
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
        }
    }

    private var report: some View {
        Form {
            Section {
                Picker("Round durations to", selection: $store.settings.roundingGridMinutes) {
                    ForEach(ProjectBook.roundingGrids, id: \.self) { Text("\($0) min").tag($0) }
                }
                Toggle("Show weekend", isOn: $store.settings.showsWeekend)
            } footer: {
                footer("Rounded per Project and Day. Activities and Time Entries stay exact.")
            }
            Section {
                MinutesRow("Fill gaps shorter than", $store.settings.gapLimitMinutes, in: 1...240)
            } footer: {
                footer("“Fill Gaps” in the Report leaves longer gaps, such as the lunch break.")
            }
            Section("Project Summaries") {
                Picker("Language", selection: $store.summaryLanguage) {
                    ForEach(SummaryLanguage.allCases, id: \.self) { language in
                        switch language {
                        case .english: Text("English").tag(language)
                        case .german: Text("German").tag(language)
                        }
                    }
                }
                LongTextRow("Summary Prompt", text: $store.summaryPrompt, default: ProjectBook.defaultSummaryPrompt)
            }
        }
    }

    private func footer(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Target Hours per weekday and the Overtime Balance's start date.
private struct WorkingHoursSettings: View {
    let store: PrototypeStore

    private var calendar: Calendar { store.data.calendar }

    var body: some View {
        Form {
            Section {
                ForEach(Weekday.allCases, id: \.self) { weekday in
                    let minutes = Binding(
                        get: { store.targetMinutes(for: weekday) },
                        set: { minutes in store.editWorkingHours { try $0.setTargetMinutes(minutes, for: weekday) } })
                    LabeledContent {
                        Text(verbatim: Format.duration(minutes: minutes.wrappedValue)).monospacedDigit()
                        Stepper(value: minutes, in: 0...(24 * 60), step: 15) { Text(verbatim: name(of: weekday)) }
                            .labelsHidden()
                    } label: {
                        Text(verbatim: name(of: weekday))
                    }
                }
            } header: {
                Text("Target Hours")
            } footer: {
                Text("Enter Days Off, such as vacation, holidays and sick leave, in the Report.")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Overtime Balance") {
                let startDate = Binding(
                    get: { store.overtimeStartDate },
                    set: { date in store.editWorkingHours { try $0.setOvertimeStartDate(date, calendar: calendar) } })
                DatePicker("Start date", selection: startDate, in: startDates, displayedComponents: .date)
            }
        }
    }

    /// The lower bound keeps a mistyped year from making the balance count centuries of Days.
    private var startDates: PartialRangeFrom<Date> {
        calendar.date(from: DateComponents(year: 2000))!...
    }

    private func name(of weekday: Weekday) -> String {
        // Calendar's symbols start with Sunday, in the UI's language.
        var calendar = calendar
        calendar.locale = .current
        return calendar.standaloneWeekdaySymbols[(weekday.rawValue + 1) % 7]
    }
}

/// A text of several lines that can be reset to its default.
struct LongTextRow: View {
    let title: LocalizedStringKey
    @Binding var text: String
    let defaultText: String
    let font: Font

    init(_ title: LocalizedStringKey, text: Binding<String>, default defaultText: String, font: Font = .body) {
        self.title = title
        _text = text
        self.defaultText = defaultText
        self.font = font
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Button("Reset to Default") { text = defaultText }
                    .disabled(text == defaultText)
            }
            TextEditor(text: $text)
                .font(font)
                .scrollContentBackground(.hidden)
                .padding(4)
                .frame(height: 230)
                .background(.background, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.separator))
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
