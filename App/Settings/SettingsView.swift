import KeyboardShortcuts
import SwiftUI
import TimetrackCore
import TimetrackMockData

/// All settings of spec #5, on mock state unless stored in TimetrackCore (PrototypeStore). Rounding, weekend, menu bar display, Target Hours and Days Off
/// already show in the prototype; the others only keep their value until the app quits.
struct SettingsView: View {
    enum Tab: String, CaseIterable {
        case general, tracking, report, hours

        var title: LocalizedStringKey {
            switch self {
            case .general: "General"
            case .tracking: "Time Tracking"
            case .report: "Report"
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
        }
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
            Section("Project Summaries") {
                Picker("Language", selection: $store.settings.summaryLanguage) {
                    ForEach(MockSettings.SummaryLanguage.allCases, id: \.self) { language in
                        switch language {
                        case .english: Text("English").tag(language)
                        case .german: Text("German").tag(language)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Summary Prompt")
                        Spacer()
                        Button("Reset to Default") { store.settings.summaryPrompt = MockSettings.defaultSummaryPrompt }
                            .disabled(store.settings.summaryPrompt == MockSettings.defaultSummaryPrompt)
                    }
                    TextEditor(text: $store.settings.summaryPrompt)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .padding(4)
                        .frame(height: 130)
                        .background(.background, in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.separator))
                }
            }
        }
    }

    private func footer(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Target Hours per weekday, the Overtime Balance's start date and the Days Off.
private struct WorkingHoursSettings: View {
    @Bindable var store: PrototypeStore
    @State private var newDayOff = LaunchOptions.now

    var body: some View {
        Form {
            Section("Target Hours") {
                ForEach(Weekday.allCases, id: \.self) { weekday in
                    let minutes = Binding(
                        get: { store.data.targetMinutes[weekday] ?? 0 },
                        set: { store.data.targetMinutes[weekday] = $0 })
                    LabeledContent {
                        Text(verbatim: Format.duration(minutes: minutes.wrappedValue)).monospacedDigit()
                        Stepper(value: minutes, in: 0...(24 * 60), step: 15) { Text(verbatim: name(of: weekday)) }
                            .labelsHidden()
                    } label: {
                        Text(verbatim: name(of: weekday))
                    }
                }
            }
            Section("Overtime Balance") {
                DatePicker("Start date", selection: $store.data.overtimeStartDate, displayedComponents: .date)
            }
            Section {
                ForEach(store.data.daysOff, id: \.self) { day in
                    HStack {
                        Text(verbatim: day.formatted(.dateTime.weekday(.wide).day().month(.wide).year()))
                        Spacer()
                        Button("Remove", systemImage: "minus.circle") { store.data = store.data.settingDayOff(day, false) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .help("Remove")
                    }
                }
                HStack {
                    DatePicker("New Day Off", selection: $newDayOff, displayedComponents: .date)
                    Button("Add") { store.data = store.data.settingDayOff(newDayOff, true) }
                }
            } header: {
                Text("Days Off")
            } footer: {
                Text("Vacation, holidays and sick leave: the Target Hours of these Days are zero.")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func name(of weekday: Weekday) -> String {
        // Calendar's symbols start with Sunday, in the UI's language.
        var calendar = store.data.calendar
        calendar.locale = .current
        return calendar.standaloneWeekdaySymbols[weekday.rawValue % 7]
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
