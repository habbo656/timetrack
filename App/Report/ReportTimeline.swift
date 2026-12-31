import AppKit
import SwiftUI
import TimetrackCore

/// Time grid for a Day or Week, below a strip with the Days Off. Planned Entries and Calendar Events lie behind the Time Entries. Clicking a block selects its Time Entry for the Delete key,
/// double-clicking edits it, double-clicking empty space creates one. Dragging a block's edge changes its start or end,
/// dragging a block moves it, dragging over empty space creates one (`TimelineDragging`).
struct ReportTimeline: View {
    let model: ReportModel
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
                .accessibilityLabel(Text(day, format: Self.spokenDay))
                .accessibilityAddTraits(editing.isSelected(day) ? .isSelected : [])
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
                        // The Day's header offers the same.
                        .accessibilityHidden(true)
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
        // The blocks tell their times.
        .accessibilityHidden(true)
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
                let segments = groups[dayStart]?.segments ?? [], plans = model.plans(on: dayStart)
                let times = TimelineLayers(tracked: segments.map(\.interval), planned: plans.map(\.interval))
                let creating = newEntry(on: dayStart)
                let placed = creating.map {
                    grid.frames(adding: $0.interval, to: $0.interval.isPlanned ? \.planned : \.tracked, of: times,
                                on: dayStart, width: geometry.size.width)
                }
                let frames = placed?.others ?? grid.frames(of: times, on: dayStart, width: geometry.size.width)
                ForEach(Array(zip(plans, frames.planned)), id: \.0.id) { plan, frame in
                    PlannedBlock(segment: plan, size: frame.size, textArea: TimelineGrid.textArea(of: frame, behind: frames.tracked))
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }
                ForEach(Array(zip(segments, frames.tracked)), id: \.0.id) { segment, frame in
                    TimelineBlock(segment: segment, size: frame.size)
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }
                if let creating, let frame = placed?.added {
                    NewTimeEntryPlaceholder(model: creating.editor)
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }
                DragPreview(day: DateInterval(start: dayStart, end: model.calendar.nextDay(after: dayStart)), grid: grid,
                            segments: segments, plans: plans, width: geometry.size.width)
                if model.calendar.isDate(day, inSameDayAs: model.openedAt) {
                    Rectangle().fill(.red).frame(height: 1.5)
                        .allowsHitTesting(false)
                        .offset(y: grid.offset(of: model.openedAt, on: dayStart))
                }
            }
        }
        .frame(maxWidth: .infinity)
        // Read Day by Day instead of line by line across them.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(day, format: Self.spokenDay))
    }

    private static let spokenDay = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)

    /// The Time Entry or Planned Entry being created, if it is on this Day.
    private func newEntry(on day: Date) -> (editor: ReportEditorModel, interval: DateInterval)? {
        guard let editor = editing.creating, case let .create(interval) = editor.kind,
              model.calendar.isDate(day, inSameDayAs: interval.start) else { return nil }
        return (editor, interval)
    }

    private func centre() {
        let start = model.book.timelineStart(days: days, visibleHours: visibleHeight / hourHeight, now: model.openedAt,
                                             calendar: model.calendar)
        scrollPosition.scrollTo(y: start * hourHeight)
    }
}

private let timelineCoordinateSpace = "timeline"

/// The part on one Day of what is being dragged, with its times and its place on release.
private struct DragPreview: View {
    let day: DateInterval
    let grid: TimelineGrid
    /// The Day's Time Entries.
    let segments: [EntrySegment]
    let plans: [PlannedSegment]
    /// The Day's column.
    let width: CGFloat
    @Environment(TimelineDragging.self) private var dragging

    var body: some View {
        if let part = dragging.interval?.intersection(with: day), part.duration > 0 {
            let others = TimelineLayers(tracked: segments.filter { $0.entry.id != dragging.segment?.entry.id }.map(\.interval),
                                        planned: plans.filter { $0.id != dragging.planned?.id }.map(\.interval))
            let isPlanned = dragging.planned != nil || (dragging.segment == nil && part.isPlanned)
            let frame = grid.frames(adding: part, to: isPlanned ? \.planned : \.tracked, of: others, on: day.start, width: width).added
            Group {
                if let segment = dragging.segment {
                    TimelineBlock(segment: segment.with(part, endOfDay: day.end), size: frame.size, isDragPreview: true)
                } else if let plan = dragging.planned {
                    PlannedBlock(segment: plan.with(part), size: frame.size, textArea: CGRect(origin: .zero, size: frame.size), isDragPreview: true)
                } else {
                    NewTimeEntryShape().overlay(alignment: .topLeading) {
                        Text(verbatim: "\(Format.time(part.start))–\(Format.time(part.end))")
                            .font(.caption)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                    }
                }
            }
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
            .allowsHitTesting(false)
        }
    }
}

private extension EntrySegment {
    /// The Time Entry's part on another Day or at other times.
    func with(_ interval: DateInterval, endOfDay: Date) -> EntrySegment {
        var segment = self
        segment.start = interval.start
        segment.end = interval.end
        segment.isRunning = entry.isRunning && interval.end < endOfDay
        return segment
    }
}

private extension PlannedSegment {
    func with(_ interval: DateInterval) -> PlannedSegment {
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
            .popover(isPresented: Binding(get: { model.isPopupOpen }, set: { if !$0 { popupClosed() } }), arrowEdge: .trailing) {
                ReportEditorView(model: model)
            }
    }

    private func popupClosed() {
        let event = NSApp.currentEvent
        model.popupClosed(byEsc: event?.type == .keyDown && event?.keyCode == 53)
        // Once macOS has finished closing it, and also a menu that did. In another window or app, `ReportWindow` reopens it later.
        RunLoop.main.perform(inModes: [.default]) {
            MainActor.assumeIsolated {
                if NSApp.keyWindow is ReportWindow { model.reopenPopup() }
            }
        }
    }
}

private struct TimelineBlock: View {
    let segment: EntrySegment
    let size: CGSize
    /// Drawn at the place the Time Entry is dragged to; the times come first, so that a short block shows them too.
    /// Opaque, since it may cover others until the release.
    var isDragPreview = false
    @Environment(ReportEditing.self) private var editing
    @Environment(TimelineDragging.self) private var dragging
    @Environment(\.self) private var environment
    @State private var hoveredEdge: TimeEntryEdge?

    var body: some View {
        let isSelected = editing.selection == segment.selection
        // Opaque, so that the text's contrast does not depend on what lies behind.
        let color = SRGBColor(Color.project(segment.project), in: environment)
            .over(SRGBColor(Color(nsColor: .windowBackgroundColor), in: environment),
                  opacity: segment.isRunning || isSelected || isDragPreview ? 1 : 0.8)
        let textColor = Color(color.textColor)
        // Two lines do not fit into a short block, which must not grow: its edges are where the times are.
        let isShort = size.height < TimelineGrid.twoLines
        // Next to the Activity, a narrow block has no room for the times; the tooltip shows them.
        let showsTimes = !isShort || size.width >= 120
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
            if !isDragPreview, showsTimes { Text(segment.timeRange).lineLimit(1) }
        }
        .font(.caption)
        .foregroundStyle(textColor)
        .padding(.horizontal, 5)
        .padding(.vertical, size.height < 32 ? 1 : 3)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(color), in: RoundedRectangle(cornerRadius: 5))
        .overlay {
            if segment.isRunning {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(textColor, style: StrokeStyle(lineWidth: isSelected ? 1 : 2, dash: [4, 3]))
                    .padding(isSelected ? 2 : 0)
            }
            if isSelected {
                RoundedRectangle(cornerRadius: 5).strokeBorder(.primary, lineWidth: 2)
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .calendarClicks(pressOpens: true) {
            if !dragging.suppressesClicks { editing.click(segment) }
        } doubleClick: {
            if !dragging.suppressesClicks { editing.open(.edit(segment.entry)) }
        } menu: {
            TimeEntryMenu(segment: segment)
        }
        .onContinuousHover { phase in
            hoveredEdge = if case let .active(point) = phase { segment.edge(at: point.y, height: size.height) } else { nil }
        }
        .pointerStyle(hoveredEdge.map { .frameResize(position: $0 == .start ? .top : .bottom) })
        .opacity(!isDragPreview && dragging.segment?.entry.id == segment.entry.id ? 0.3 : 1)
        .help(tooltip)
        .accessibilityLabel(Text(verbatim: tooltip.replacing("\n", with: ", ")))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var tooltip: String {
        "\(segment.activity.description)\n\(segment.timeRange)\n\(Format.projectName(segment.project)) (\(Format.duration(minutes: segment.minutes)))"
    }
}
