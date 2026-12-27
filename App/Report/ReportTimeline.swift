import AppKit
import SwiftUI
import TimetrackCore
import TimetrackMockData

/// Time grid for a Day or Week, below a strip with the Days Off. Clicking a block selects its Time Entry for the Delete key,
/// double-clicking edits it, double-clicking empty space creates one. Dragging a block's edge changes its start or end,
/// dragging a block moves it, dragging over empty space creates one (`TimelineDragging`).
struct ReportTimeline: View {
    let model: ReportPrototypeModel
    let days: [Date]
    /// The Days by their start.
    let groups: [Date: DayGroup]
    /// Each change centres the Timeline again, as on opening; otherwise it keeps its scroll position.
    let centringRequests: Int

    private let hourHeight: CGFloat = 44
    private let gutterWidth: CGFloat = 48
    @Environment(ReportEditing.self) private var editing
    @State private var stripSize = CGSize.zero
    @State private var scrollPosition = ScrollPosition(y: 0)
    @State private var dragging = TimelineDragging()
    @State private var gridWidth: CGFloat = 0
    @State private var visibleHeight: CGFloat = 0
    /// Resets also when the gesture is cancelled, unlike its `onEnded`.
    @GestureState private var isDragging = false

    private var grid: TimelineGrid {
        TimelineGrid(days: days, calendar: model.calendar, hourHeight: hourHeight, gutterWidth: gutterWidth, width: gridWidth)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            daysOffStrip
            Divider()
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 0) {
                    hourGutter
                    ForEach(days, id: \.self) { day in
                        dayColumn(day)
                        if day != days.last { Divider() }
                    }
                }
                .frame(height: hourHeight * 24)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
                .coordinateSpace(.named(timelineCoordinateSpace))
                .simultaneousGesture(dragGesture)
                .onChange(of: isDragging) { if !isDragging { dragging.end() } }
                .onDisappear { dragging.end() }
            }
            .scrollPosition($scrollPosition)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { visibleHeight = $0 }
            .task(id: centringRequests) {
                // Scrolling is ignored before the first layout pass, and other Days may change the visible height.
                try? await Task.sleep(for: .milliseconds(50))
                if !Task.isCancelled { centre() }
            }
            .onChange(of: days) { dragging.cancel() }
        }
        .environment(dragging)
    }

    /// On the whole grid, so that it survives changes of the blocks.
    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(timelineCoordinateSpace))
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { dragging.drag(from: $0.startLocation, to: $0.location, grid: grid, model: model, editing: editing) }
            .onEnded { _ in dragging.release() }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: gutterWidth, height: 1)
            ForEach(days, id: \.self) { day in
                let isToday = model.calendar.isDate(day, inSameDayAs: model.openedAt)
                VStack(spacing: 2) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(day.formatted(.dateTime.day()))
                        .font(.title3.weight(isToday ? .bold : .regular))
                        .foregroundStyle(isToday ? Color.accentColor : .primary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
                .calendarClicks {
                    editing.clickDay(day)
                } doubleClick: {
                    editing.newDayOff(on: day)
                } menu: {
                    NewDayOffButton(day: day)
                }
            }
        }
    }

    /// The Days Off, as Outlook shows all-day events. Some space below the bars stays free for a double-click.
    private var daysOffStrip: some View {
        let bars = model.daysOffBars(on: days)
        return HStack(spacing: 0) {
            Color.clear.frame(width: gutterWidth, height: 1)
            HStack(spacing: 0) {
                ForEach(days, id: \.self) { day in
                    Rectangle().fill(editing.isSelected(day) ? Color.accentColor.opacity(0.25) : .clear)
                        .contentShape(Rectangle())
                        .calendarClicks {
                            editing.clickDay(day)
                        } doubleClick: {
                            editing.newDayOff(on: day)
                        } menu: {
                            NewDayOffButton(day: day)
                        }
                        .selectsDaysByDragging(from: day, rows: [days], size: stripSize, editing: editing)
                        .help("Double-click to enter a Day Off")
                    if day != days.last { Divider() }
                }
            }
            .coordinateSpace(.named(daysCoordinateSpace))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { stripSize = $0 }
            .overlay { DaysOffBars(bars: bars, columnCount: days.count).padding(.top, 3) }
        }
        .frame(height: DaysOffBars.height(lanes: max(DaysOffBars.laneCount(bars), 1)) + 11)
    }

    private var hourGutter: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                Text(verbatim: HourFormat.text(hour: hour))
                    .font(.caption2.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 6)
                    .offset(y: hour == 0 ? 0 : -6)
                    .frame(width: gutterWidth, height: hourHeight, alignment: .topTrailing)
            }
        }
        .frame(width: gutterWidth)
        .contentShape(Rectangle())
        .onTapGesture { editing.deselect() }
    }

    private func dayColumn(_ day: Date) -> some View {
        let dayStart = model.calendar.startOfDay(for: day)
        return ZStack(alignment: .topLeading) {
            // Hour lines
            VStack(spacing: 0) {
                ForEach(0..<24, id: \.self) { _ in
                    Rectangle().fill(.quaternary).frame(height: 0.5)
                    Spacer(minLength: 0).frame(height: hourHeight - 0.5)
                }
            }
            if groups[dayStart]?.isDayOff == true {
                Rectangle().fill(.quaternary.opacity(0.4))
            }
            GeometryReader { geometry in
                // Below the blocks, so it only receives clicks on empty space.
                Color.clear.contentShape(Rectangle())
                    .gesture(SpatialTapGesture(count: 2).onEnded { tap in
                        if !grid.moments(at: tap.location.y, on: dayStart).contains(where: editing.create) { NSSound.beep() }
                    })
                    // At once, not only when no second click follows.
                    .simultaneousGesture(TapGesture().onEnded { editing.deselect() })
                let segments = groups[dayStart]?.segments ?? []
                ForEach(segments) { segment in
                    let height = grid.height(from: segment.start, to: segment.end, on: dayStart)
                    let left = grid.isHalfWidth(segment, among: segments, on: dayStart) ? geometry.size.width / 2 : 0
                    TimelineBlock(segment: segment, height: height)
                        .frame(width: geometry.size.width - left - 4, height: height)
                        .offset(x: left + 2, y: grid.offset(of: segment.start, on: dayStart))
                }
                if let creating = editing.creating, case let .create(interval) = creating.kind,
                   model.calendar.isDate(day, inSameDayAs: interval.start) {
                    NewTimeEntryPlaceholder(model: creating)
                        .frame(width: geometry.size.width - 4, height: grid.height(from: interval.start, to: interval.end, on: dayStart))
                        .offset(x: 2, y: grid.offset(of: interval.start, on: dayStart))
                }
                DragPreview(day: DateInterval(start: dayStart, end: model.calendar.nextDay(after: dayStart)), grid: grid,
                            width: geometry.size.width - 4)
                if model.calendar.isDate(day, inSameDayAs: model.openedAt) {
                    Rectangle().fill(.red).frame(height: 1.5)
                        .allowsHitTesting(false)
                        .offset(y: grid.offset(of: model.openedAt, on: dayStart))
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func centre() {
        let start = model.book.timelineStart(days: days, visibleHours: visibleHeight / hourHeight, now: model.openedAt,
                                             calendar: model.calendar)
        scrollPosition.scrollTo(y: start * hourHeight)
    }
}

private let timelineCoordinateSpace = "timeline"

/// The part on one Day of what is being dragged, with its times on release.
private struct DragPreview: View {
    let day: DateInterval
    let grid: TimelineGrid
    let width: CGFloat
    @Environment(TimelineDragging.self) private var dragging

    var body: some View {
        if let part = dragging.interval?.intersection(with: day), part.duration > 0 {
            let height = grid.height(from: part.start, to: part.end, on: day.start)
            Group {
                if let segment = dragging.segment {
                    TimelineBlock(segment: segment.with(part), height: height, isDragPreview: true)
                } else {
                    NewTimeEntryShape().overlay(alignment: .topLeading) {
                        Text(verbatim: "\(Format.time(part.start))–\(Format.time(part.end))")
                            .font(.caption)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                    }
                }
            }
            .frame(width: width, height: height)
            .offset(x: 2, y: grid.offset(of: part.start, on: day.start))
            .allowsHitTesting(false)
        }
    }
}

private extension EntrySegment {
    func with(_ interval: DateInterval) -> EntrySegment {
        var segment = self
        segment.start = interval.start
        segment.end = interval.end
        return segment
    }
}

private struct NewTimeEntryShape: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(.tint.opacity(0.2))
            .strokeBorder(.tint, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
    }
}

/// Marks the place of a new Time Entry and anchors its popup.
private struct NewTimeEntryPlaceholder: View {
    let model: ReportEditorModel

    var body: some View {
        NewTimeEntryShape()
            .popover(isPresented: Binding(get: { true }, set: { if !$0 { model.close() } }), arrowEdge: .trailing) {
                ReportEditorView(model: model)
            }
    }
}

private struct TimelineBlock: View {
    let segment: EntrySegment
    let height: CGFloat
    /// Drawn at the place the Time Entry is dragged to; the times come first, so that a short block shows them too.
    var isDragPreview = false
    @Environment(ReportEditing.self) private var editing
    @Environment(TimelineDragging.self) private var dragging
    @State private var hoveredEdge: TimeEntryEdge?

    var body: some View {
        let color = Color.project(segment.project)
        let isSelected = editing.selection == segment.selection
        // Two lines do not fit into a short block, which must not grow: its edges are where the times are.
        let isShort = height < 29
        let layout = isShort ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 1))
        layout {
            if isDragPreview { Text(segment.timeRange).lineLimit(1).layoutPriority(1) }
            HStack(spacing: 4) {
                if segment.isRunning {
                    Image(systemName: "record.circle")
                }
                Text(segment.activity.description).fontWeight(.medium).lineLimit(isShort ? 1 : 2)
            }
            .layoutPriority(isDragPreview ? 0 : 1)
            if !isDragPreview { Text(segment.timeRange).lineLimit(1).opacity(0.85) }
        }
        .font(.caption)
        .foregroundStyle(.white)
        .padding(.horizontal, 5)
        .padding(.vertical, height < 32 ? 1 : 3)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(color.opacity(segment.isRunning || isSelected ? 1 : 0.8), in: RoundedRectangle(cornerRadius: 5))
        .overlay {
            if segment.isRunning {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(.white, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    .padding(isSelected ? 2 : 0)
            }
            if isSelected {
                RoundedRectangle(cornerRadius: 5).strokeBorder(.primary, lineWidth: 2)
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .calendarClicks {
            if !dragging.suppressesClicks { editing.click(segment) }
        } doubleClick: {
            if !dragging.suppressesClicks { editing.open(.edit(segment.entry)) }
        } menu: {
            TimeEntryMenu(segment: segment)
        }
        .onContinuousHover { phase in
            hoveredEdge = if case let .active(point) = phase { segment.edge(at: point.y, height: height) } else { nil }
        }
        .pointerStyle(hoveredEdge.map { .frameResize(position: $0 == .start ? .top : .bottom) })
        .opacity(!isDragPreview && dragging.segment?.entry.id == segment.entry.id ? 0.3 : 1)
        .help(tooltip)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var tooltip: String {
        "\(segment.activity.description)\n\(segment.timeRange)\n\(Format.projectName(segment.project)) (\(Format.duration(minutes: segment.minutes)))"
    }
}
