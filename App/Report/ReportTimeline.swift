import AppKit
import SwiftUI
import TimetrackMockData

/// Time grid for a Day or Week, below a strip with the Days Off. Clicking a block selects its Time Entry for the Delete key,
/// double-clicking edits it, double-clicking empty space creates one; drag & drop is deferred to #2.
struct ReportTimeline: View {
    let model: ReportPrototypeModel
    let days: [Date]

    private let hourHeight: CGFloat = 44
    private let gutterWidth: CGFloat = 48
    @Environment(ReportEditing.self) private var editing
    @State private var stripSize = CGSize.zero
    @State private var scrollPosition = ScrollPosition(y: 0)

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
            }
            .scrollPosition($scrollPosition)
            .task {
                // Scrolling in onAppear is ignored before the first layout pass.
                try? await Task.sleep(for: .milliseconds(50))
                scrollToCurrentTime()
            }
            .onChange(of: days) { scrollToCurrentTime() }
        }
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
                .contextMenu { NewDayOffButton(day: day) }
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
                Text(verbatim: String(format: "%02d:00", hour))
                    .font(.caption2.monospacedDigit())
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
            if model.isDayOff(dayStart) {
                Rectangle().fill(.quaternary.opacity(0.4))
            }
            GeometryReader { geometry in
                // Below the blocks, so it only receives clicks on empty space.
                Color.clear.contentShape(Rectangle())
                    .gesture(SpatialTapGesture(count: 2).onEnded { tap in
                        let moment = dayStart.addingTimeInterval(Double(tap.location.y / hourHeight) * 3600)
                        if !editing.create(at: moment) { NSSound.beep() }
                    })
                    // At once, not only when no second click follows.
                    .simultaneousGesture(TapGesture().onEnded { editing.deselect() })
                ForEach(model.segments(on: dayStart)) { segment in
                    TimelineBlock(segment: segment)
                        .frame(width: geometry.size.width - 4, height: max(height(for: segment), 16))
                        .offset(x: 2, y: offset(of: segment.start, from: dayStart))
                }
                if let creating = editing.creating, case let .create(interval) = creating.kind,
                   model.calendar.isDate(day, inSameDayAs: interval.start) {
                    NewTimeEntryPlaceholder(model: creating)
                        .frame(width: geometry.size.width - 4, height: max(CGFloat(interval.duration / 3600) * hourHeight, 16))
                        .offset(x: 2, y: offset(of: interval.start, from: dayStart))
                }
                if model.calendar.isDate(day, inSameDayAs: model.openedAt) {
                    Rectangle().fill(.red).frame(height: 1.5)
                        .allowsHitTesting(false)
                        .offset(y: offset(of: model.openedAt, from: dayStart))
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func offset(of date: Date, from dayStart: Date) -> CGFloat {
        CGFloat(date.timeIntervalSince(dayStart) / 3600) * hourHeight
    }

    private func height(for segment: EntrySegment) -> CGFloat {
        CGFloat(segment.end.timeIntervalSince(segment.start) / 3600) * hourHeight
    }

    /// Opens with the current time in view, two hours of context above it.
    private func scrollToCurrentTime() {
        let hour = model.calendar.component(.hour, from: model.openedAt)
        scrollPosition.scrollTo(y: CGFloat(max(hour - 2, 0)) * hourHeight)
    }
}

/// Marks the place of a new Time Entry and anchors its popup.
private struct NewTimeEntryPlaceholder: View {
    let model: ReportEditorModel

    var body: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(.tint.opacity(0.2))
            .strokeBorder(.tint, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            .popover(isPresented: Binding(get: { true }, set: { if !$0 { model.close() } }), arrowEdge: .trailing) {
                ReportEditorView(model: model)
            }
    }
}

private struct TimelineBlock: View {
    let segment: EntrySegment
    @Environment(ReportEditing.self) private var editing

    var body: some View {
        let color = Color.project(segment.project)
        let selection = ReportEditing.Selection.timeEntry(segment.entry.id, day: segment.day)
        let isSelected = editing.selection == selection
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                if segment.isRunning {
                    Image(systemName: "record.circle")
                }
                Text(segment.activity.description).fontWeight(.medium).lineLimit(2)
            }
            Text(segment.timeRange)
                .opacity(0.85)
        }
        .font(.caption)
        .foregroundStyle(.white)
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
            editing.select(selection)
        } doubleClick: {
            editing.open(.edit(segment.entry))
        } menu: {
            TimeEntryMenu(segment: segment)
        }
        .help(tooltip)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var tooltip: String {
        "\(segment.activity.description)\n\(Format.projectName(segment.project)) (\(Format.duration(minutes: segment.minutes)))"
    }
}
