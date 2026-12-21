import SwiftUI
import TimetrackMockData

/// The form behind every Report editor: edit, create, split and reassign a Time Entry, change an Activity.
struct ReportEditorView: View {
    @Bindable var model: ReportEditorModel
    @FocusState private var isTextFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                if model.isSplit {
                    GridRow {
                        label("Split at")
                        timePicker($model.splitTime)
                    }
                } else {
                    GridRow {
                        label("Activity")
                        TextField("Description @Project", text: $model.text)
                            .textFieldStyle(.roundedBorder)
                            .focused($isTextFocused)
                    }
                }
                if model.showsTimes {
                    GridRow {
                        label("Start")
                        timePicker($model.start)
                    }
                    GridRow {
                        label("End")
                        if model.isRunning {
                            Text("now").foregroundStyle(.secondary)
                        } else {
                            timePicker($model.end)
                        }
                    }
                }
            }
            if let hint {
                Text(hint).font(.callout).foregroundStyle(.secondary)
            }
            if let notice = model.notice {
                NoticeLabel(text: notice)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { model.close() }
                    .keyboardShortcut(.cancelAction)
                Button(actionTitle) { model.apply() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canApply)
            }
        }
        .padding(16)
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { isTextFocused = true }
        .alert("Merge Activities?", isPresented: Binding(
            get: { model.collision != nil }, set: { if !$0 { model.collision = nil } }
        ), presenting: model.collision) { _ in
            Button("Merge") { model.apply(merging: true) }
            Button("Cancel", role: .cancel) {}
        } message: { collision in
            Text("There is already an identical Activity “\(collision.existing.description)”. Merging moves all Time Entries to it.")
        }
    }

    private var title: LocalizedStringKey {
        switch model.kind {
        case .edit: "Edit Time Entry"
        case .create: "New Time Entry"
        case .split: "Split Time Entry"
        case .reassign: "Reassign Activity"
        case .changeActivity: "Edit Activity"
        }
    }

    private var actionTitle: LocalizedStringKey {
        switch model.kind {
        case .create: "Create"
        case .split: "Split"
        default: "Save"
        }
    }

    private var hint: LocalizedStringKey? {
        switch model.kind {
        case .reassign: "Changes this Time Entry only."
        case .changeActivity: "Applies to all Time Entries of this Activity."
        default: nil
        }
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
    }

    private func timePicker(_ selection: Binding<Date>) -> some View {
        DatePicker(selection: selection, displayedComponents: [.date, .hourAndMinute]) { EmptyView() }
            .labelsHidden()
    }
}

/// Edit actions on one Time Entry, for its Timeline block and its row in the side panel.
struct TimeEntryMenu: View {
    let entry: MockTimeEntry
    @Environment(ReportEditing.self) private var editing

    var body: some View {
        let neighbours = editing.store.data.adjacentTimeEntries(to: entry.id)
        Button("Edit…") { editing.open(.edit(entry)) }
        Button("Reassign Activity…") { editing.open(.reassign(entry)) }
        Divider()
        Button("Split…") { editing.open(.split(entry)) }
        if let previous = neighbours.previous { mergeButton(previous) }
        if let next = neighbours.next { mergeButton(next) }
        if neighbours.previous == nil, neighbours.next == nil {
            Button("Merge with Adjacent") {}.disabled(true)
        }
        Divider()
        Button("Delete…", role: .destructive) {
            if editing.store.mayEdit() { editing.deleting = entry }
        }
    }

    private func mergeButton(_ neighbour: MockTimeEntry) -> some View {
        let name = editing.store.data.activity(neighbour.activityID)?.description ?? ""
        let end = neighbour.end.map(Format.time) ?? Format.now
        return Button("Merge with “\(name)” (\(Format.time(neighbour.start))–\(end))") {
            editing.merge(entry, with: neighbour)
        }
    }
}
