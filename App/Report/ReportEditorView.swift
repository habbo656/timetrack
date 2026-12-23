import SwiftUI
import TimetrackCore
import TimetrackMockData

/// The form behind every Report editor: edit, create and split a Time Entry, change an Activity.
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
                        HStack {
                            timePicker($model.start)
                            Button("previous") { model.setStartToPrevious() }
                                .disabled(model.previousEnd == nil)
                                .help(previousHelp)
                        }
                    }
                    GridRow {
                        label("End")
                        if model.isRunning {
                            Text("now").foregroundStyle(.secondary)
                        } else {
                            HStack {
                                timePicker($model.end)
                                Button("next") { model.setEndToNext() }
                                    .disabled(model.nextStart == nil)
                                    .help(nextHelp)
                            }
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
        .background { if model.showsTimes { neighbourShortcuts } }
        .onAppear { isTextFocused = true }
        .alert("Merge Activities?", isPresented: Binding(
            get: { model.collision != nil }, set: { if !$0 { model.collision = nil } }
        ), presenting: model.collision) { _ in
            Button("Merge") { model.apply(merging: true) }
            Button("Cancel", role: .cancel) {}
        } message: { collision in
            Text("There is already an identical Activity “\(collision.description)”. Merging moves all Time Entries to it.")
        }
    }

    private var title: LocalizedStringKey {
        switch model.kind {
        case .edit: "Edit Time Entry"
        case .create: "New Time Entry"
        case .split: "Split Time Entry"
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
        case .edit: "Changes this Time Entry only."
        case .changeActivity: "Applies to all Time Entries of this Activity."
        default: nil
        }
    }

    /// ⌥⌘↑ and ⌥⌘↓, on invisible buttons that are always enabled: while a disabled button (or none) has the shortcut,
    /// a focused date field takes the key and changes its date.
    private var neighbourShortcuts: some View {
        Group {
            Button("previous") { model.setStartToPrevious() }
                .keyboardShortcut(.upArrow, modifiers: [.option, .command])
            Button("next") { model.setEndToNext() }
                .keyboardShortcut(.downArrow, modifiers: [.option, .command])
        }
        .focusable(false)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var previousHelp: LocalizedStringKey {
        guard let previous = model.previousEnd else { return "No previous Time Entry on this Day" }
        return "Start at \(Format.time(previous.time)), the end of “\(previous.activity)” (⌥⌘↑)"
    }

    private var nextHelp: LocalizedStringKey {
        guard let next = model.nextStart else { return "No next Time Entry on this Day" }
        return "End at \(Format.time(next.time)), the start of “\(next.activity)” (⌥⌘↓)"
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
        let neighbours = editing.store.adjacentTimeEntries(to: entry.id)
        Button("Edit…") { editing.open(.edit(entry)) }
        Divider()
        Button("Split…") { editing.open(.split(entry)) }
        ForEach(neighbours) { mergeButton($0) }
        if neighbours.isEmpty {
            Button("Merge with Adjacent") {}.disabled(true)
        }
        Divider()
        Button("Delete…", role: .destructive) {
            if editing.store.requestEdit() { editing.deleting = entry }
        }
    }

    private func mergeButton(_ neighbour: MockTimeEntry) -> some View {
        let name = editing.store.activityDescription(neighbour.activityID)
        let end = Format.end(neighbour.end)
        return Button("Merge with “\(name)” (\(Format.time(neighbour.start))–\(end))") {
            editing.merge(entry, with: neighbour.id)
        }
    }
}
