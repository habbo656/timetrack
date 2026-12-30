import SwiftUI
import TimetrackCore

/// A Planned Entry or Calendar Event in the Timeline: paler than tracked time. A Planned Entry has its Project's colour as
/// a bar at the left, an event an outline and a calendar symbol.
struct PlannedBlock: View {
    let segment: PlannedSegment
    let size: CGSize
    /// The part of the block that no tracked time covers.
    let textArea: CGRect
    /// Drawn at the place it is dragged to; the times come first, as in a Time Entry's block.
    var isDragPreview = false
    @Environment(ReportEditing.self) private var editing
    @Environment(TimelineDragging.self) private var dragging
    @Environment(\.self) private var environment
    @State private var hoveredEdge: TimeEntryEdge?

    var body: some View {
        let item = segment.item, color = Color.project(segment.project)
        let isSelected = editing.selection == item.selection
        // Opaque, since it may cover others while it is dragged.
        let background = SRGBColor(color, in: environment)
            .over(SRGBColor(Color(nsColor: .windowBackgroundColor), in: environment), opacity: isSelected || isDragPreview ? 0.38 : 0.2)
        let isShort = textArea.height < TimelineGrid.twoLines
        let layout = isShort ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 1))
        layout {
            if isDragPreview { Text(verbatim: segment.timeRange).lineLimit(1).layoutPriority(1) }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                // In a narrow block, the title needs the room; the outline marks an event as well.
                if isEvent, textArea.width >= 60 { Image(systemName: "calendar") }
                Text(verbatim: item.title).fontWeight(.medium).lineLimit(isShort ? 1 : 2)
            }
            if !isDragPreview, !isShort { Text(verbatim: segment.timeRange).lineLimit(1) }
        }
        .font(.caption)
        .foregroundStyle(Color(background.textColor))
        // Beside the coloured bar.
        .padding(.leading, textArea.minX > 0 || isEvent ? 4 : 8)
        .padding(.trailing, 3)
        .padding(.vertical, textArea.height < 32 ? 1 : 3)
        .frame(width: textArea.width, height: textArea.height, alignment: .topLeading)
        .clipped()
        .padding(.leading, textArea.minX)
        .padding(.top, textArea.minY)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(Color(background))
        .overlay(alignment: .leading) { if !isEvent { color.frame(width: 4) } }
        .overlay {
            if isEvent, !isSelected { RoundedRectangle(cornerRadius: 5).strokeBorder(.secondary, lineWidth: 1) }
            if isSelected { RoundedRectangle(cornerRadius: 5).strokeBorder(.primary, lineWidth: 2) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .calendarClicks(pressOpens: true) {
            if !dragging.suppressesClicks { editing.select(item.selection) }
        } doubleClick: {
            guard !dragging.suppressesClicks else { return }
            switch item {
            case let .planned(entry): editing.open(.editPlanned(entry))
            case let .event(event): editing.beginTakingOver(event)
            }
        } menu: {
            switch item {
            case let .planned(entry): PlannedEntryMenu(entry: entry)
            case let .event(event): CalendarEventMenu(event: event)
            }
        }
        .onContinuousHover { phase in
            hoveredEdge = if case let .active(point) = phase { segment.edge(at: point.y, height: size.height) } else { nil }
        }
        .pointerStyle(hoveredEdge.map { .frameResize(position: $0 == .start ? .top : .bottom) })
        .opacity(!isDragPreview && dragging.planned?.id == segment.id ? 0.3 : 1)
        .help(tooltip)
        .accessibilityLabel(Text(verbatim: tooltip.replacing("\n", with: ", ")))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var isEvent: Bool {
        if case .event = segment.item { true } else { false }
    }

    private var tooltip: String {
        if isEvent {
            let title = String(localized: "Outlook event: \(segment.item.title)", comment: "Tooltip of a calendar event in the Timeline")
            return "\(title)\n\(segment.timeRange)"
        }
        let title = String(localized: "Planned: \(segment.item.title)", comment: "Tooltip of a Planned Entry in the Timeline")
        return "\(title)\n\(segment.timeRange)\n\(Format.projectName(segment.project))"
    }
}

private struct PlannedEntryMenu: View {
    let entry: PlannedEntryValue
    @Environment(ReportEditing.self) private var editing

    var body: some View {
        Button("Edit…") { editing.open(.editPlanned(entry)) }
        if editing.store.projectBook.canTakeOver(entry) {
            Button("Take Over…") { editing.beginTakingOver(entry.id) }
        }
        Divider()
        Button("Delete", role: .destructive) { editing.deletePlanned(entry.id) }
    }
}

private struct CalendarEventMenu: View {
    let event: CalendarEvent
    @Environment(ReportEditing.self) private var editing

    var body: some View {
        if editing.store.projectBook.canTakeOver(event) {
            Button("Take Over…") { editing.beginTakingOver(event) }
            Divider()
        }
        Button("Hide") { editing.hide(event) }
    }
}

extension PlannedItem {
    /// Of the preview and of the undo step.
    var takeOverTitle: String {
        switch self {
        case .planned: String(localized: "Take Over Planned Entry")
        case .event: String(localized: "Take Over Outlook Event", comment: "Title of the preview, and undo menu item's action")
        }
    }
}

/// Taking over a Planned Entry or event: its Project, and what becomes of the tracked time it overlaps.
struct TakeOverView: View {
    let item: PlannedItem
    let editing: ReportEditing
    private let preselectedProjectID: ProjectValue.ID?
    @State private var projectID: ProjectValue.ID?

    init(item: PlannedItem, editing: ReportEditing) {
        self.item = item
        self.editing = editing
        preselectedProjectID = editing.store.preselectedProjectID(for: item)
        _projectID = State(initialValue: preselectedProjectID)
    }

    var body: some View {
        // Its end may pass while this is open, which changes what taking it over does.
        TimelineView(.everyMinute) { _ in content }
            .padding(16)
            .frame(width: 480)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var content: some View {
        let changes = editing.store.takeOverChanges(item)
        return VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: item.takeOverTitle).font(.headline)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.title).fontWeight(.medium)
                Group {
                    if editing.store.projectBook.isOngoing(item) {
                        Text("Runs from \(Format.time(item.start)), booked until \(Format.time(item.end))")
                    } else {
                        Text(verbatim: "\(Format.time(item.start))–\(Format.time(item.end))")
                    }
                }
                .foregroundStyle(.secondary)
            }
            Picker("Project", selection: $projectID) {
                Text("No Project").tag(ProjectValue.ID?.none)
                ForEach(editing.store.data.projects.filter { !$0.isArchived || $0.id == preselectedProjectID }) {
                    Text(verbatim: Format.projectName($0)).tag(Optional($0.id))
                }
            }
            Divider()
            if changes.isEmpty {
                Text("No tracked time changes.").foregroundStyle(.secondary)
            } else {
                Text("This changes tracked time:").fontWeight(.medium)
                if changes.count > 8 {
                    ScrollView { TakeOverChanges(changes: changes) }.frame(height: 260)
                } else {
                    TakeOverChanges(changes: changes)
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { editing.takingOver = nil }.keyboardShortcut(.cancelAction)
                Button("Take Over") { editing.takeOver(item, projectID: projectID) }.keyboardShortcut(.defaultAction)
            }
        }
    }
}

private struct TakeOverChanges: View {
    let changes: [TakeOverChange]

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 8) {
            ForEach(changes) { change in
                GridRow {
                    Text(verbatim: change.activityDescription).lineLimit(2)
                    Text(verbatim: Self.range(change.start, change.end)).foregroundStyle(.secondary)
                    Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
                    if change.rest.isEmpty {
                        Text("removed").foregroundStyle(.red)
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(change.rest, id: \.start) { Text(verbatim: Self.range($0.start, $0.end)) }
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.callout.monospacedDigit())
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func range(_ start: Date, _ end: Date?) -> String { "\(Format.time(start))–\(Format.end(end))" }
}
