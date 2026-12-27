import SwiftUI
import TimetrackCore

/// The period a Days Off dialog was opened for.
struct DaysOffEdit: Identifiable {
    let id = UUID()
    /// `nil` for a new one.
    let periodID: DaysOffPeriod.ID?
    let first: Date
    let last: Date
}

/// The from/to dialog for a new or an existing period of Days Off.
struct DaysOffEditorView: View {
    let edit: DaysOffEdit
    let editing: ReportEditing
    @State private var first: Date
    @State private var last: Date
    /// Why the last attempt to save failed.
    @State private var refusal: String?

    init(edit: DaysOffEdit, editing: ReportEditing) {
        self.edit = edit
        self.editing = editing
        _first = State(initialValue: edit.first)
        _last = State(initialValue: edit.last)
    }

    var body: some View {
        let isNew = edit.periodID == nil
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New Day Off" : "Edit Days Off").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    label("From")
                    DatePicker("From", selection: $first, in: earliest..., displayedComponents: .date).labelsHidden()
                }
                GridRow {
                    label("To")
                    DatePicker("To", selection: $last, in: first..., displayedComponents: .date).labelsHidden()
                }
            }
            .onChange(of: first) { old, new in
                // A single Day stays one when it is moved.
                if editing.store.data.calendar.isDate(last, inSameDayAs: old) || last < new { last = new }
            }
            .onChange(of: [first, last]) { refusal = nil }
            Text("The Target Hours of these Days are zero.").font(.callout).foregroundStyle(.secondary)
            if let refusal {
                NoticeLabel(text: refusal)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { editing.daysOffEdit = nil }
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? "Create" : "Save", action: save)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 320)
        .fixedSize(horizontal: false, vertical: true)
        // A focused date picker keeps Return from the default button.
        .onKeyPress(.return) {
            save()
            return .handled
        }
    }

    /// Where the date pickers begin: earlier only when the dialog was opened there.
    private var earliest: Date { min(editing.store.data.calendar.earliestSelectableDay, edit.first) }

    private func save() { refusal = editing.save(edit, first: first, last: last) }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text).foregroundStyle(.secondary).gridColumnAlignment(.trailing).accessibilityHidden(true)
    }
}
