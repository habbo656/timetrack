import SwiftUI
import TimetrackCore

/// A Planned Entry in the Timeline: paler than tracked time, with its Project's colour as a bar at the left.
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
        let entry = segment.entry, color = Color.project(segment.project)
        let isSelected = editing.selection == .planned(entry.id)
        // Opaque, since it may cover others while it is dragged.
        let background = SRGBColor(color, in: environment)
            .over(SRGBColor(Color(nsColor: .windowBackgroundColor), in: environment), opacity: isSelected || isDragPreview ? 0.38 : 0.2)
        let isShort = textArea.height < TimelineGrid.twoLines
        let layout = isShort ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 1))
        layout {
            if isDragPreview { Text(verbatim: segment.timeRange).lineLimit(1).layoutPriority(1) }
            Text(verbatim: entry.description).fontWeight(.medium).lineLimit(isShort ? 1 : 2)
            if !isDragPreview, !isShort { Text(verbatim: segment.timeRange).lineLimit(1) }
        }
        .font(.caption)
        .foregroundStyle(Color(background.textColor))
        // Beside the coloured bar.
        .padding(.leading, textArea.minX > 0 ? 4 : 8)
        .padding(.trailing, 3)
        .padding(.vertical, textArea.height < 32 ? 1 : 3)
        .frame(width: textArea.width, height: textArea.height, alignment: .topLeading)
        .clipped()
        .padding(.leading, textArea.minX)
        .padding(.top, textArea.minY)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(Color(background))
        .overlay(alignment: .leading) { color.frame(width: 4) }
        .overlay {
            if isSelected { RoundedRectangle(cornerRadius: 5).strokeBorder(.primary, lineWidth: 2) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .calendarClicks(pressOpens: true) {
            if !dragging.suppressesClicks { editing.select(.planned(entry.id)) }
        } doubleClick: {
            if !dragging.suppressesClicks { editing.open(.editPlanned(entry)) }
        } menu: {
            PlannedEntryMenu(entry: entry)
        }
        .onContinuousHover { phase in
            hoveredEdge = if case let .active(point) = phase { segment.edge(at: point.y, height: size.height) } else { nil }
        }
        .pointerStyle(hoveredEdge.map { .frameResize(position: $0 == .start ? .top : .bottom) })
        .opacity(!isDragPreview && dragging.planned?.id == entry.id ? 0.3 : 1)
        .help(tooltip)
        .accessibilityLabel(Text(verbatim: tooltip.replacing("\n", with: ", ")))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var tooltip: String {
        let title = String(localized: "Planned: \(segment.entry.description)", comment: "Tooltip of a Planned Entry in the Timeline")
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

/// Taking over a Planned Entry: its Project, and what becomes of the tracked time it overlaps.
struct TakeOverView: View {
    let plan: PlannedEntryValue
    let editing: ReportEditing
    @State private var projectID: ProjectValue.ID?

    init(plan: PlannedEntryValue, editing: ReportEditing) {
        self.plan = plan
        self.editing = editing
        _projectID = State(initialValue: plan.projectID)
    }

    var body: some View {
        // Its end may pass while this is open, which changes what taking it over does.
        TimelineView(.everyMinute) { _ in content }
            .padding(16)
            .frame(width: 480)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var content: some View {
        let changes = editing.store.takeOverChanges(plan)
        return VStack(alignment: .leading, spacing: 14) {
            Text("Take Over Planned Entry").font(.headline)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: plan.description).fontWeight(.medium)
                Group {
                    if editing.store.projectBook.isOngoing(plan) {
                        Text("Runs from \(Format.time(plan.start)), booked until \(Format.time(plan.end))")
                    } else {
                        Text(verbatim: "\(Format.time(plan.start))–\(Format.time(plan.end))")
                    }
                }
                .foregroundStyle(.secondary)
            }
            Picker("Project", selection: $projectID) {
                Text("No Project").tag(ProjectValue.ID?.none)
                ForEach(editing.store.data.projects.filter { !$0.isArchived || $0.id == plan.projectID }) {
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
                Button("Take Over") { editing.takeOver(plan, projectID: projectID) }.keyboardShortcut(.defaultAction)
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
