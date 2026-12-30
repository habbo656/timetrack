import SwiftUI
import TimetrackCore

extension CalendarError {
    var notice: String {
        switch self {
        case .notAllowedYet:
            String(localized: "macOS has to ask you once more whether Timetrack may read your calendars, as after an update. Until then, the events are not updated.",
                   comment: "Notice about the calendar")
        case .denied:
            String(localized: "Timetrack is not allowed to read your calendars. Allow full access in System Settings › Privacy & Security › Calendars.",
                   comment: "Notice about the calendar")
        case .noCalendar:
            String(localized: "There is no calendar on this Mac. Add your account in System Settings › Internet Accounts.",
                   comment: "Notice about the calendar")
        case .notStored:
            String(localized: "The calendar could not be connected. Please try again.", comment: "Notice about the calendar")
        }
    }

    /// Where the user can solve it.
    var systemSettings: URL? {
        switch self {
        case .denied: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
        case .noCalendar: URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")
        case .notAllowedYet, .notStored: nil
        }
    }
}

extension AppStore {
    func disconnectCalendar() {
        attempt(String(localized: "The calendar could not be disconnected. Please try again.", comment: "Hint after disconnecting the calendar failed")) {
            try calendarSync.disconnect()
        }
    }

    /// Connects the simulated calendar, which then gets into this state. Only in isolated runs.
    func simulateCalendar(_ state: SimulatedCalendar.State) async {
        guard LaunchOptions.usesIsolatedStore, let provider = calendarSync.provider as? SimulatedCalendar else { return }
        if state == .noCalendar { provider.state = state }
        await calendarSync.connect()
        provider.state = state
        calendarSync.refresh()
    }
}

/// Connecting macOS Calendar, and choosing the calendars to show.
struct CalendarSettings: View {
    let store: AppStore
    private var calendar: CalendarSync { store.calendarSync }

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    if calendar.isConnecting {
                        ProgressView().controlSize(.small)
                    } else if calendar.isConnected {
                        Button("Disconnect") { store.disconnectCalendar() }
                    } else {
                        Button("Connect…") { Task { await calendar.connect() } }
                    }
                } label: {
                    Text("Calendar events")
                    if calendar.isConnected { Text("Connected") }
                }
                if let problem = calendar.problem { ProblemRow(calendar: calendar, problem: problem) }
            } header: {
                Text("Apple Calendar")
            } footer: {
                Text("The Report shows the events of the Calendar app of this Mac, and you can take them over as tracked time. Timetrack never changes them, and keeps their titles and times on this Mac.")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            if calendar.isConnected, calendar.problem == nil {
                Section {
                    ForEach(calendar.calendars) { source in
                        Toggle(isOn: isShown(source)) {
                            Text(verbatim: source.title)
                            Text(verbatim: source.account)
                        }
                    }
                } header: {
                    Text("Shown Calendars")
                }
            }
        }
        .onAppear { calendar.refresh() }
        .onChange(of: calendar.isConnected) { _, isConnected in
            if isConnected { VoiceOver.announce(String(localized: "Connected")) }
        }
    }

    private func isShown(_ source: EventCalendar) -> Binding<Bool> {
        Binding { calendar.shownCalendarIDs.contains(source.id) } set: { isShown in
            store.attempt { try calendar.setShown(source.id, isShown) }
        }
    }
}

/// Tells in the Report that the events are no longer updated until the user does something.
struct CalendarNotice: View {
    let calendar: CalendarSync

    var body: some View {
        if calendar.isConnected, let problem = calendar.problem {
            Divider()
            ProblemRow(calendar: calendar, problem: problem)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        }
    }
}

/// What is wrong, with a button that helps.
private struct ProblemRow: View {
    let calendar: CalendarSync
    let problem: CalendarError
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 12) {
            NoticeLabel(text: problem.notice)
            Spacer()
            if let url = problem.systemSettings {
                Button("Open System Settings…") { openURL(url) }
            } else if problem == .notAllowedYet {
                Button("Allow Access…") { Task { await calendar.connect() } }
            }
        }
        .onChange(of: problem, initial: true) { VoiceOver.announce(problem.notice) }
        // Back from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in calendar.refresh() }
    }
}
