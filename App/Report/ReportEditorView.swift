import SwiftUI
import TimetrackCore

/// The form behind every Report editor: edit, create and split a Time Entry, plan one, change an Activity.
struct ReportEditorView: View {
    @Bindable var model: ReportEditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                if model.isSplit {
                    GridRow {
                        label("Split at")
                        timePicker($model.splitTime).accessibilityLabel("Split at")
                    }
                } else {
                    GridRow {
                        label("Activity")
                        ProjectTextField(text: $model.text, data: model.data, completion: model.completion, focusesOnAppear: true)
                            .accessibilityLabel("Activity")
                    }
                }
                if model.showsTimes {
                    GridRow {
                        label("Start")
                        HStack {
                            timePicker($model.start).accessibilityLabel("Start")
                            neighbourButton("Take the start from the previous Time Entry", systemImage: "backward.fill",
                                            isEnabled: model.canSetStartToPrevious, help: previousHelp) { model.setStartToPrevious() }
                        }
                    }
                    GridRow {
                        label("End")
                        if model.isRunning {
                            Text("now").foregroundStyle(.secondary)
                        } else {
                            HStack {
                                timePicker($model.end).accessibilityLabel("End")
                                neighbourButton("Take the end from the next Time Entry", systemImage: "forward.fill",
                                                isEnabled: model.canSetEndToNext, help: nextHelp) { model.setEndToNext() }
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
                // It may start while the editor is open.
                TimelineView(.everyMinute) { _ in
                    if model.canTakeOver {
                        Button("Take Over…") { model.applyAndTakeOver() }.disabled(!model.canApply)
                    }
                }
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
        case .create: model.isPlanned ? "New Planned Entry" : "New Time Entry"
        case .editPlanned: "Edit Planned Entry"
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
        case .create where model.isPlanned: "Ends in the future, so it becomes a Planned Entry, which does not count as tracked time."
        case .editPlanned: "Does not count as tracked time until you take it over."
        case .changeActivity: "Applies to all Time Entries of this Activity, on all Days."
        default: nil
        }
    }

    /// ⌥⌘↑ and ⌥⌘↓, on invisible buttons that are always enabled: while a disabled button (or none) has the shortcut,
    /// a focused date field takes the key and changes its date.
    private var neighbourShortcuts: some View {
        Group {
            Button { model.setStartToPrevious() } label: { EmptyView() }
                .keyboardShortcut(.upArrow, modifiers: [.option, .command])
            Button { model.setEndToNext() } label: { EmptyView() }
                .keyboardShortcut(.downArrow, modifiers: [.option, .command])
        }
        .focusable(false)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var previousHelp: LocalizedStringKey {
        guard let previous = model.previousEnd else { return "No previous Time Entry on this Day" }
        guard model.canSetStartToPrevious else { return "Already starts at the end of “\(previous.activity)”" }
        return "Start at \(Format.time(previous.time)), the end of “\(previous.activity)” (⌥⌘↑)"
    }

    private var nextHelp: LocalizedStringKey {
        guard let next = model.nextStart else { return "No next Time Entry on this Day" }
        guard model.canSetEndToNext else { return "Already ends at the start of “\(next.activity)”" }
        return "End at \(Format.time(next.time)), the start of “\(next.activity)” (⌥⌘↓)"
    }

    /// The symbol's frame has a fixed width, so that both buttons line up. `title` is for VoiceOver.
    private func neighbourButton(_ title: LocalizedStringKey, systemImage: String, isEnabled: Bool, help: LocalizedStringKey,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage).labelStyle(.iconOnly).frame(width: 18)
        }
        .disabled(!isEnabled)
        .help(help)
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
    }

    private func timePicker(_ selection: Binding<Date>) -> some View {
        DatePicker(selection: selection, in: model.earliestDate..., displayedComponents: [.date, .hourAndMinute]) { EmptyView() }
            .labelsHidden()
    }
}

/// Edit actions on one Time Entry, for its Timeline block and its row in the side panel.
struct TimeEntryMenu: View {
    let segment: EntrySegment
    @Environment(ReportEditing.self) private var editing

    private var entry: TimeEntryValue { segment.entry }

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
        Button("Delete", role: .destructive) { editing.delete(entry.id, on: segment.day) }
    }

    private func mergeButton(_ neighbour: TimeEntryValue) -> some View {
        let name = editing.store.activityDescription(neighbour.activityID)
        let end = Format.end(neighbour.end)
        return Button("Merge with “\(name)” (\(Format.time(neighbour.start))–\(end))") {
            editing.merge(entry, with: neighbour.id)
        }
    }
}
