import SwiftUI
import TimetrackCore

extension CalendarError {
    /// Whether signing in again may help.
    var needsSignIn: Bool {
        switch self {
        case .signInExpired, .refused, .needsAdministrator: true
        case .cancelled, .unreachable, .notStored: false
        }
    }

    func notice(isConnected: Bool) -> String {
        switch self {
        case .cancelled:
            String(localized: "The sign-in was not completed. If Microsoft asked for an administrator's approval, your IT department has to approve Timetrack first.",
                   comment: "Notice about the Outlook calendar")
        case .needsAdministrator:
            String(localized: "Your organization has to approve Timetrack first. Ask your IT department, then connect again.",
                   comment: "Notice about the Outlook calendar")
        case .refused:
            String(localized: "Microsoft refused access to the calendar. Your organization may not allow it.", comment: "Notice about the Outlook calendar")
        case .signInExpired:
            String(localized: "The sign-in to Outlook has expired. The events are no longer updated.", comment: "Notice about the Outlook calendar")
        case .unreachable where isConnected:
            String(localized: "Outlook cannot be reached. The last known events are shown.", comment: "Notice about the Outlook calendar")
        case .unreachable:
            String(localized: "Microsoft cannot be reached. Check your internet connection.", comment: "Notice about the Outlook calendar")
        case .notStored:
            String(localized: "The sign-in could not be saved in the Keychain.", comment: "Notice about the Outlook calendar")
        }
    }
}

extension AppStore {
    func disconnectCalendar() {
        attempt(String(localized: "The calendar could not be disconnected. Please try again.", comment: "Hint after disconnecting the Outlook calendar failed")) {
            try calendarSync.disconnect()
        }
    }

    /// Connects the simulated calendar, which then gets into this state. Only in isolated runs.
    func simulateCalendar(_ state: SimulatedCalendar.State) async {
        guard LaunchOptions.usesIsolatedStore, let provider = calendarSync.provider as? SimulatedCalendar else { return }
        if state == .administrator { provider.state = state }
        await calendarSync.connect()
        provider.state = state
        await calendarSync.refresh()
    }
}

/// Connecting the Outlook calendar.
struct CalendarSettings: View {
    let store: AppStore
    private var calendar: CalendarSync { store.calendarSync }

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    if calendar.isConnecting {
                        ProgressView().controlSize(.small)
                        Text("Waiting for the sign-in…").foregroundStyle(.secondary)
                    } else if calendar.isConnected {
                        Button("Disconnect") { store.disconnectCalendar() }
                    } else {
                        Button("Connect…", action: connect)
                    }
                } label: {
                    Text(verbatim: "Microsoft 365")
                    if calendar.isConnected {
                        if let refreshedAt = calendar.refreshedAt {
                            Text("Connected, updated \(refreshedAt.formatted(date: .abbreviated, time: .shortened))")
                        } else {
                            Text("Connected")
                        }
                    }
                }
                if let problem = calendar.signInProblem {
                    NoticeLabel(text: problem.notice(isConnected: false))
                }
                if let problem = calendar.problem, !calendar.isConnecting {
                    HStack {
                        NoticeLabel(text: problem.notice(isConnected: calendar.isConnected))
                        Spacer()
                        if calendar.isConnected, problem.needsSignIn { Button("Sign In Again…", action: connect) }
                    }
                }
            } header: {
                Text("Outlook Calendar")
            } footer: {
                Text("The Report shows the events of your calendar, and you can take them over as tracked time. Timetrack only reads their titles and times, never changes them, and keeps them on this Mac. You sign in on Microsoft's own page.")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task { await calendar.refresh() }
        .onChange(of: calendar.signInProblem) { _, problem in
            if let problem { VoiceOver.announce(problem.notice(isConnected: false)) }
        }
        .onChange(of: calendar.problem) { _, problem in
            if let problem { VoiceOver.announce(problem.notice(isConnected: true)) }
        }
        .onChange(of: calendar.isConnected) { _, isConnected in
            if isConnected { VoiceOver.announce(String(localized: "Connected")) }
        }
    }

    private func connect() {
        Task { await calendar.connect() }
    }
}

/// Tells in the Report that the events are no longer updated until the user does something.
struct CalendarNotice: View {
    let calendar: CalendarSync

    var body: some View {
        if calendar.isConnected, let problem = calendar.problem, problem.needsSignIn {
            Divider()
            HStack(spacing: 12) {
                NoticeLabel(text: problem.notice(isConnected: true))
                Spacer()
                Button("Sign In Again…") { Task { await calendar.connect() } }.disabled(calendar.isConnecting)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .onChange(of: problem, initial: true) { VoiceOver.announce(problem.notice(isConnected: true)) }
        }
    }
}
