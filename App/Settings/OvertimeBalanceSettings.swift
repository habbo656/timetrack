import SwiftUI
import TimetrackCore

/// The Overtime Balance's start date and Opening Balance, read-only, with the dialog to set them.
struct OvertimeBalanceSection: View {
    let store: PrototypeStore
    @State private var edit: OvertimeStartEdit?
    /// Read by `body`: without a stored start date or a Time Entry, the balance starts today.
    @State private var dayChanges = 0

    var body: some View {
        let _ = dayChanges
        let start = store.overtimeStart
        Section("Overtime Balance") {
            LabeledContent("Start date") { Text(verbatim: Format.day(start.date)).monospacedDigit() }
            LabeledContent("Balance at the start of the day") {
                Text(verbatim: Format.duration(minutes: start.openingBalanceMinutes, signed: true)).monospacedDigit()
            }
            HStack {
                Spacer()
                Button("Change…") { edit = OvertimeStartEdit(start: store.overtimeStart) }
            }
        }
        .sheet(item: $edit) { OvertimeStartEditorView(start: $0.start, store: store) }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in dayChanges += 1 }
        .onAppear(perform: openForSnapshot)
    }

    private func openForSnapshot() {
        guard let snapshot = LaunchOptions.overtimeBalance else { return }
        let calendar = store.data.calendar
        store.editWorkingHours {
            try $0.setOvertimeStart(calendar.date(byAdding: .month, value: -1, to: LaunchOptions.now)!,
                                    openingBalanceMinutes: -195, calendar: calendar)
        }
        if snapshot == .change { edit = OvertimeStartEdit(start: store.overtimeStart) }
    }
}

/// What the dialog starts with.
private struct OvertimeStartEdit: Identifiable {
    let id = UUID()
    let start: OvertimeStart
}

/// The dialog for the start date and the Opening Balance. Nothing is stored before "Save".
private struct OvertimeStartEditorView: View {
    let store: PrototypeStore
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var balance: String
    /// Read by `body`, so that the new today can be chosen after midnight.
    @State private var dayChanges = 0

    init(start: OvertimeStart, store: PrototypeStore) {
        self.store = store
        // A date in the future, stored when that was possible, can no longer be chosen.
        _date = State(initialValue: min(start.date, store.selectableOvertimeStartDates.upperBound))
        let typed = LaunchOptions.usesIsolatedStore ? LaunchOptions.inputText : ""
        _balance = State(initialValue: typed.isEmpty ? Format.duration(minutes: start.openingBalanceMinutes) : typed)
    }

    /// `nil` while the text is not a duration.
    private var minutes: Int? { Format.minutes(balance, signed: true) }

    var body: some View {
        let _ = dayChanges
        VStack(alignment: .leading, spacing: 14) {
            Text("Change Overtime Balance").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    label("Start date")
                    DatePicker("Start date", selection: $date, in: store.selectableOvertimeStartDates, displayedComponents: .date)
                        .labelsHidden()
                }
                GridRow {
                    label("Balance at the start of the day")
                    HStack(spacing: 4) {
                        TextField("Balance at the start of the day", text: $balance).labelsHidden().monospacedDigit().frame(width: 70)
                        Stepper("Balance at the start of the day") { step(30) } onDecrement: { step(-30) }.labelsHidden()
                    }
                }
            }
            if minutes == nil {
                NoticeLabel(text: String(localized: "Enter the balance as 12:30, 12.5 or -3:15."))
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(.defaultAction).disabled(minutes == nil)
            }
        }
        .padding(16)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in dayChanges += 1 }
        // A focused date picker keeps Return from the default button.
        .onKeyPress(.return) {
            save()
            return .handled
        }
    }

    private func save() {
        guard let minutes else { return }
        let isSaved = store.editWorkingHours {
            try $0.setOvertimeStart(date, openingBalanceMinutes: minutes, calendar: store.data.calendar)
        }
        if isSaved { dismiss() }
    }

    private func step(_ change: Int) {
        let limit = Format.maximalHours * 60
        balance = Format.duration(minutes: min(max((minutes ?? 0) + change, -limit), limit))
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text).foregroundStyle(.secondary).gridColumnAlignment(.trailing).accessibilityHidden(true)
    }
}
