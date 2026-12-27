import SwiftUI
import TimetrackCore

/// The current Target Hours, read-only, and the planned change below them.
struct TargetHoursSection: View {
    let store: PrototypeStore
    @State private var edit: TargetHoursEdit?
    /// Read by `body`, so that a planned change becomes the current one at midnight while Settings is open.
    @State private var dayChanges = 0

    private var calendar: Calendar { store.data.calendar }

    var body: some View {
        let _ = dayChanges
        let current = store.currentTargetHours
        let planned = store.plannedTargetHours
        Section {
            LabeledContent("Hours per week") { Text(verbatim: Format.duration(minutes: current.weekMinutes)).monospacedDigit() }
            LabeledContent("Working days") { Text(verbatim: Format.weekdays(current.workingDays)) }
            HStack {
                Spacer()
                Button("Change…") { edit = .change(from: current, today: LaunchOptions.now) }
            }
            if let planned, let validFrom = planned.validFrom {
                LabeledContent {
                    Button("Edit…") { edit = .planned(planned) }
                    Button("Remove") { store.editWorkingHours { try $0.removePlannedTargetHours(calendar: calendar) } }
                } label: {
                    Text("From \(Format.day(validFrom))")
                    Text(verbatim: Format.targetHours(planned))
                }
            }
        } header: {
            Text("Target Hours")
        } footer: {
            Text("Enter Days Off, such as vacation, holidays and sick leave, in the Report.")
                .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(item: $edit) { TargetHoursEditorView(edit: $0, store: store) }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in dayChanges += 1 }
        .onAppear(perform: openForSnapshot)
    }

    private func openForSnapshot() {
        guard let editor = LaunchOptions.targetHours else { return }
        let today = LaunchOptions.now
        store.editWorkingHours {
            try $0.setTargetHours(weekMinutes: 30 * 60, workingDays: [.monday, .tuesday, .thursday],
                                  validFrom: calendar.date(byAdding: .month, value: 2, to: today)!, calendar: calendar)
        }
        switch editor {
        case .planned: break
        case .change:
            edit = .change(from: store.currentTargetHours, today: calendar.date(byAdding: .month, value: -1, to: today)!)
        case .edit: edit = store.plannedTargetHours.map(TargetHoursEdit.planned)
        }
    }
}

/// What the Target Hours dialog starts with.
struct TargetHoursEdit: Identifiable {
    let id = UUID()
    let isPlanned: Bool
    let weekMinutes: Int
    let workingDays: Set<Weekday>
    let validFrom: Date

    static func change(from current: TargetHoursPeriod, today: Date) -> Self {
        Self(isPlanned: false, weekMinutes: current.weekMinutes, workingDays: current.workingDays, validFrom: today)
    }

    static func planned(_ planned: TargetHoursPeriod) -> Self {
        Self(isPlanned: true, weekMinutes: planned.weekMinutes, workingDays: planned.workingDays, validFrom: planned.validFrom!)
    }
}

/// The dialog for new Target Hours or the planned change. Nothing is stored before "Save".
private struct TargetHoursEditorView: View {
    let edit: TargetHoursEdit
    let store: PrototypeStore
    @Environment(\.dismiss) private var dismiss
    @State private var hours: String
    @State private var workingDays: Set<Weekday>
    @State private var validFrom: Date
    /// Read by `body`: at midnight a chosen "today" becomes a past Day, which `consequences` must say.
    @State private var dayChanges = 0

    init(edit: TargetHoursEdit, store: PrototypeStore) {
        self.edit = edit
        self.store = store
        _hours = State(initialValue: Format.duration(minutes: edit.weekMinutes))
        _workingDays = State(initialValue: edit.workingDays)
        _validFrom = State(initialValue: edit.validFrom)
    }

    /// `nil` while the text is not a duration.
    private var weekMinutes: Int? { Format.minutes(hours) }

    private var problem: String? {
        guard let weekMinutes else { return String(localized: "Enter the hours as 38:30 or 38.5.") }
        return switch ProjectBook.targetHoursError(weekMinutes: weekMinutes, workingDays: workingDays) {
        case .negative: String(localized: "Enter the hours as 38:30 or 38.5.")
        case .noWorkingDay: String(localized: "Choose at least one working day.")
        case .moreThanADay: String(localized: "A Day cannot have more than 24 hours.")
        case nil: nil
        }
    }

    var body: some View {
        let _ = dayChanges
        VStack(alignment: .leading, spacing: 14) {
            Text(edit.isPlanned ? "Edit Planned Target Hours" : "Change Target Hours").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    label("Hours per week")
                    HStack(spacing: 4) {
                        TextField("Hours per week", text: $hours).labelsHidden().monospacedDigit().frame(width: 70)
                        Stepper("Hours per week") { step(30) } onDecrement: { step(-30) }.labelsHidden()
                    }
                }
                GridRow {
                    label("Working days")
                    HStack(spacing: 4) {
                        ForEach(Weekday.allCases, id: \.self) { weekday in
                            Toggle(isOn: isWorkingDay(weekday)) { Text(verbatim: Format.weekday(weekday)).frame(minWidth: 24) }
                                .toggleStyle(.button)
                        }
                    }
                }
                GridRow {
                    label("Valid from")
                    DatePicker("Valid from", selection: $validFrom, in: store.data.calendar.selectableDays,
                               displayedComponents: .date).labelsHidden()
                }
            }
            if let problem {
                NoticeLabel(text: problem)
            }
            consequences
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(.defaultAction).disabled(problem != nil)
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

    /// What saving changes besides adding these Target Hours.
    @ViewBuilder private var consequences: some View {
        let today = store.data.calendar.startOfDay(for: LaunchOptions.now)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(store.targetHoursReplaced(from: validFrom), id: \.validFrom) { replaced in
                if let date = replaced.validFrom {
                    if date <= today {
                        Text("Replaces the Target Hours valid from \(Format.day(date)): \(Format.targetHours(replaced)).")
                    } else if !edit.isPlanned {
                        Text("Replaces the planned change from \(Format.day(date)): \(Format.targetHours(replaced)).")
                    }
                }
            }
            if store.data.calendar.startOfDay(for: validFrom) < today {
                Text("The Report and the Overtime Balance are recalculated from this Day on.")
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func save() {
        guard problem == nil, let weekMinutes else { return }
        store.editWorkingHours {
            try $0.setTargetHours(weekMinutes: weekMinutes, workingDays: workingDays, validFrom: validFrom, calendar: store.data.calendar)
        }
        dismiss()
    }

    private func step(_ change: Int) {
        hours = Format.duration(minutes: min(max((weekMinutes ?? edit.weekMinutes) + change, 0), 7 * 24 * 60))
    }

    private func isWorkingDay(_ weekday: Weekday) -> Binding<Bool> {
        Binding(get: { workingDays.contains(weekday) },
                set: { isOn in
                    if isOn { workingDays.insert(weekday) } else { workingDays.remove(weekday) }
                })
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text).foregroundStyle(.secondary).gridColumnAlignment(.trailing).accessibilityHidden(true)
    }
}

private extension Format {
    static func day(_ date: Date) -> String { period(first: date, last: date) }

    /// "30:00 · Mon, Tue, Thu".
    static func targetHours(_ period: TargetHoursPeriod) -> String {
        "\(duration(minutes: period.weekMinutes)) · \(weekdays(period.workingDays))"
    }

    /// "Mon", in the UI's language.
    static func weekday(_ weekday: Weekday) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        // Calendar's symbols start with Sunday.
        return calendar.shortStandaloneWeekdaySymbols[(weekday.rawValue + 1) % 7]
    }

    /// "Mon–Fri" for three or more Days in a row, else "Mon, Tue, Thu".
    static func weekdays(_ days: Set<Weekday>) -> String {
        let sorted = days.sorted { $0.rawValue < $1.rawValue }
        guard let first = sorted.first, let last = sorted.last else { return "–" }
        if sorted.count > 2, last.rawValue - first.rawValue == sorted.count - 1 {
            return "\(weekday(first))–\(weekday(last))"
        }
        return sorted.map(weekday).joined(separator: ", ")
    }

    /// Far more than a week has, which the core refuses with its reason; more would overflow.
    private static let maximalHours = 9999

    /// "38:30", "38.5", "38,5" or "38" as minutes.
    static func minutes(_ text: String) -> Int? {
        let text = text.trimmingCharacters(in: .whitespaces)
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 2 {
            guard parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }), parts[1].count == 2,
                  let hours = Int(parts[0]), let minutes = Int(parts[1]), hours <= maximalHours, minutes < 60 else { return nil }
            return hours * 60 + minutes
        }
        guard text.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," }),
              let hours = Double(text.replacingOccurrences(of: ",", with: ".")), hours <= Double(maximalHours) else { return nil }
        return Int((hours * 60).rounded())
    }
}
