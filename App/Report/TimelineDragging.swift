import AppKit
import SwiftUI
import TimetrackCore

/// The Timeline's geometry: which Day and time a point is at.
struct TimelineGrid {
    let days: [Date]
    let calendar: Calendar
    let hourHeight: CGFloat
    let gutterWidth: CGFloat
    /// Including the hour gutter.
    let width: CGFloat

    /// `nil` left of the Days, in the hour gutter.
    func day(at point: CGPoint) -> Date? { point.x < gutterWidth ? nil : nearestDay(to: point) }

    func nearestDay(to point: CGPoint) -> Date? {
        guard !days.isEmpty, width > gutterWidth else { return nil }
        let column = Int((point.x - gutterWidth) / (width - gutterWidth) * CGFloat(days.count))
        return days[min(max(column, 0), days.count - 1)]
    }

    /// `day` is the start of the Day, here and below.
    func offset(of moment: Date, on day: Date) -> CGFloat {
        CGFloat(calendar.clockHours(of: moment, on: day)) * hourHeight
    }

    /// Where the blocks of these times are in the Day's column of `width` (`TimelineColumn.layered`).
    func frames(of times: TimelineLayers<DateInterval>, on day: Date, width: CGFloat) -> TimelineLayers<CGRect> {
        func extents(_ intervals: [DateInterval]) -> [ClosedRange<Double>] {
            intervals.map { calendar.blockRange(from: $0.start, to: $0.end, on: day, minimum: Double(Self.minimumBlockHeight / hourHeight)) }
        }
        func frame(_ extent: ClosedRange<Double>, _ place: ClosedRange<Double>) -> CGRect {
            let gap: CGFloat = place.upperBound < 0.999 ? 1 : 0
            return CGRect(x: 2 + CGFloat(place.lowerBound) * (width - 4), y: CGFloat(extent.lowerBound) * hourHeight,
                          width: max(CGFloat(place.upperBound - place.lowerBound) * (width - 4) - gap, 0),
                          height: CGFloat(extent.upperBound - extent.lowerBound) * hourHeight)
        }
        let tracked = extents(times.tracked), planned = extents(times.planned)
        let places = TimelineColumn.layered(tracked: tracked, planned: planned)
        return TimelineLayers(tracked: zip(tracked, places.tracked).map(frame), planned: zip(planned, places.planned).map(frame))
    }

    /// The place of one more block in a layer of `others`, and the places they get beside it.
    func frames(adding interval: DateInterval, to layer: WritableKeyPath<TimelineLayers<DateInterval>, [DateInterval]>,
                of others: TimelineLayers<DateInterval>, on day: Date, width: CGFloat) -> (added: CGRect, others: TimelineLayers<CGRect>) {
        let index = others[keyPath: layer].firstIndex { interval.start < $0.start } ?? others[keyPath: layer].count
        var times = others
        times[keyPath: layer].insert(interval, at: index)
        var frames = frames(of: times, on: day, width: width)
        let isPlanned = layer == \.planned
        let added = isPlanned ? frames.planned.remove(at: index) : frames.tracked.remove(at: index)
        return (added, frames)
    }

    /// One line of text.
    private static let minimumBlockHeight: CGFloat = 16

    /// Two in the hour the clocks repeat, the earlier first.
    func moments(at y: CGFloat, on day: Date) -> [Date] {
        calendar.moments(atClockHours: Double(y / hourHeight), on: day)
    }

    /// In the hour the clocks repeat, the one on the same side of the change as `reference`.
    func moment(at y: CGFloat, on day: Date, sameSideAs reference: Date) -> Date {
        calendar.moment(atClockHours: Double(y / hourHeight), on: day, sameSideAs: reference)
    }

    /// Where a Planned Entry's block has room for its text, within the block: above or below the tracked blocks in front of
    /// it, or else in the strip they leave at the right.
    static func textArea(of block: CGRect, behind tracked: [CGRect]) -> CGRect {
        let covering = tracked.filter { $0.intersects(block) }
        guard let top = covering.map(\.minY).min(), let bottom = covering.map(\.maxY).max(), let right = covering.map(\.maxX).max() else {
            return CGRect(origin: .zero, size: block.size)
        }
        if top - block.minY >= twoLines { return CGRect(x: 0, y: 0, width: block.width, height: top - block.minY) }
        if block.maxY - bottom >= twoLines { return CGRect(x: 0, y: bottom - block.minY, width: block.width, height: block.maxY - bottom) }
        // Beside a block in a later column, there is nothing in front.
        let left = max(right - block.minX, 0)
        return CGRect(x: left, y: 0, width: max(block.width - left, 0), height: block.height)
    }

    /// The height of a block that shows the times below the description.
    static let twoLines: CGFloat = 29

    enum Block {
        case tracked(EntrySegment, CGRect)
        case planned(PlannedSegment, CGRect)
    }

    /// The block at a point on the Day; tracked time lies in front.
    func block(at point: CGPoint, of segments: [EntrySegment], plans: [PlannedSegment], on day: Date) -> Block? {
        guard let column = days.firstIndex(of: day) else { return nil }
        let width = (width - gutterWidth) / CGFloat(days.count)
        let local = CGPoint(x: point.x - gutterWidth - CGFloat(column) * width, y: point.y)
        let frames = frames(of: .init(tracked: segments.map(\.interval), planned: plans.map(\.interval)), on: day, width: width)
        return zip(segments, frames.tracked).first { $1.contains(local) }.map(Block.tracked)
            ?? zip(plans, frames.planned).first { $1.contains(local) }.map(Block.planned)
    }

    /// The edge grabbed at `y` in a block of `height`; `nil` for its inside and for one that is not there to grab.
    static func edge(at y: CGFloat, height: CGFloat, hasStart: Bool, hasEnd: Bool) -> TimeEntryEdge? {
        let reach = min(6, height / 4)
        if y < reach, hasStart { return .start }
        if y > height - reach, hasEnd { return .end }
        return nil
    }
}

extension DateInterval {
    /// Whether a new entry with these times is a Planned Entry.
    var isPlanned: Bool { end > LaunchOptions.now }
}

/// The Timeline's two layers: tracked time and, behind it, Planned Entries and Calendar Events; each by start.
struct TimelineLayers<Element> {
    var tracked: [Element] = []
    var planned: [Element] = []
}

extension EntrySegment {
    var interval: DateInterval { DateInterval(start: start, end: end) }

    /// The edge grabbed at `y` in this segment's block of `height`; `nil` for its inside, for a cut at midnight and for
    /// the end of the running Time Entry.
    func edge(at y: CGFloat, height: CGFloat) -> TimeEntryEdge? {
        TimelineGrid.edge(at: y, height: height, hasStart: start == entry.start, hasEnd: end == entry.end)
    }
}

extension PlannedSegment {
    /// `nil` also for a cut at midnight and for an event, which cannot be changed.
    func edge(at y: CGFloat, height: CGFloat) -> TimeEntryEdge? {
        guard case .planned = item else { return nil }
        return TimelineGrid.edge(at: y, height: height, hasStart: start == item.start, hasEnd: end == item.end)
    }
}

/// One drag in the Timeline: changes the start or end of a Time Entry or Planned Entry, moves it or creates one. The core decides where it
/// may go; nothing is stored before the release.
@MainActor
@Observable
final class TimelineDragging {
    /// The dragged part of a Time Entry; `nil` without a drag and while dragging over empty space.
    private(set) var segment: EntrySegment?
    /// The dragged part of a Planned Entry.
    private(set) var planned: PlannedSegment?
    /// The times on release; `nil` without a drag.
    private(set) var interval: DateInterval?
    /// The clicks of a drag's release do not count.
    @ObservationIgnored private(set) var suppressesClicks = false

    /// From the first movement to the release, also when nothing can be dragged or after Esc.
    @ObservationIgnored private var isPointerDown = false
    @ObservationIgnored private var intervalAt: ((CGPoint) -> DateInterval?)?
    @ObservationIgnored private var drop: ((DateInterval) -> Void)?
    @ObservationIgnored private var escapeMonitor: Any?

    func drag(from start: CGPoint, to point: CGPoint, grid: TimelineGrid, model: ReportModel, editing: ReportEditing) {
        if !isPointerDown {
            isPointerDown = true
            begin(at: start, grid: grid, model: model, editing: editing)
        }
        // Set only when it changes: the pointer moves far more often than the snapped times.
        if let new = intervalAt?(point), new != interval { interval = new }
    }

    func release() {
        let drop = drop, interval = interval
        end()
        if let drop, let interval { drop(interval) }
    }

    /// Also when SwiftUI cancels the gesture; does nothing after `release`.
    func end() {
        guard isPointerDown else { return }
        cancel()
        isPointerDown = false
        // The release's click arrives with the same event.
        DispatchQueue.main.async { self.suppressesClicks = false }
    }

    /// Nothing changes; the rest of the drag is ignored.
    func cancel() {
        segment = nil
        planned = nil
        interval = nil
        intervalAt = nil
        drop = nil
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
    }

    // MARK: Internals

    private static let escapeKeyCode: UInt16 = 53

    private func begin(at point: CGPoint, grid: TimelineGrid, model: ReportModel, editing: ReportEditing) {
        guard let day = grid.day(at: point) else { return }
        switch grid.block(at: point, of: model.segments(on: day), plans: model.plans(on: day), on: day) {
        case let .tracked(grabbed, frame):
            if let edge = grabbed.edge(at: point.y - frame.minY, height: frame.height) {
                guard editing.store.requestEdit() else { return }
                beginResizing(grabbed, edge, at: point, grid: grid, model: model, editing: editing)
            } else {
                guard let entry = model.book.timeEntry(grabbed.entry.id), model.book.canMove(entry, calendar: grid.calendar),
                      editing.store.requestEdit() else { return }
                beginMoving(grabbed, grabbedAt: point.y - grid.offset(of: grabbed.start, on: day), grid: grid, model: model, editing: editing)
            }
            segment = grabbed
        case let .planned(grabbed, frame):
            let edge = grabbed.edge(at: point.y - frame.minY, height: frame.height)
            guard case let .planned(plan) = grabbed.item, edge != nil || model.book.canMove(plan, calendar: grid.calendar), editing.store.requestEdit() else { return }
            beginDragging(plan, grabbed, edge, at: point, on: day, grid: grid, model: model, editing: editing)
            planned = grabbed
        case nil:
            guard editing.store.requestEdit() else { return }
            beginCreating(at: point, on: day, grid: grid, model: model, editing: editing)
        }
        suppressesClicks = true
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == Self.escapeKeyCode else { return event }
            MainActor.assumeIsolated { self?.cancel() }
            return nil
        }
    }

    private func beginResizing(_ segment: EntrySegment, _ edge: TimeEntryEdge, at point: CGPoint, grid: TimelineGrid,
                               model: ReportModel, editing: ReportEditing) {
        let id = segment.entry.id, book = model.book
        let edgeTime = edge == .start ? segment.start : segment.end
        let edgeOffset = grid.offset(of: edgeTime, on: segment.day)
        intervalAt = { location in
            guard let entry = book.timeEntry(id) else { return nil }
            let moment = grid.moment(at: edgeOffset + location.y - point.y, on: segment.day, sameSideAs: edgeTime)
            let time = book.draggedTime(of: edge, of: entry, to: moment, calendar: grid.calendar)
            return switch edge {
            // Not up to `model.openedAt`: the Report may have been open for hours, and the start may lie after that.
            case .start: DateInterval(start: time, end: entry.end ?? max(LaunchOptions.now, time))
            case .end: DateInterval(start: entry.start, end: time)
            }
        }
        drop = { interval in
            editing.changeTimes(of: segment.entry, to: interval)
            editing.select(.timeEntry(id, day: segment.day))
        }
    }

    private func beginMoving(_ segment: EntrySegment, grabbedAt y: CGFloat, grid: TimelineGrid, model: ReportModel,
                             editing: ReportEditing) {
        let id = segment.entry.id, book = model.book
        var last = DateInterval(start: segment.start, end: segment.end)
        intervalAt = { location in
            guard let entry = book.timeEntry(id), let day = grid.nearestDay(to: location) else { return nil }
            let start = grid.moment(at: location.y - y, on: day, sameSideAs: segment.start)
            last = book.movedInterval(of: entry, toStart: start, on: day, last: last, calendar: grid.calendar)
            return last
        }
        drop = { interval in
            editing.changeTimes(of: segment.entry, to: interval)
            editing.select(.timeEntry(id, day: grid.calendar.startOfDay(for: interval.start)))
        }
    }

    private func beginDragging(_ plan: PlannedEntryValue, _ segment: PlannedSegment, _ edge: TimeEntryEdge?, at point: CGPoint, on day: Date, grid: TimelineGrid,
                               model: ReportModel, editing: ReportEditing) {
        let book = model.book
        let grabbedTime = edge == .end ? segment.end : segment.start
        let grabbedAt = point.y - grid.offset(of: grabbedTime, on: day)
        intervalAt = { location in
            guard let target = edge == nil ? grid.nearestDay(to: location) : day else { return nil }
            let moment = grid.moment(at: location.y - grabbedAt, on: target, sameSideAs: grabbedTime)
            return if let edge {
                book.resized(plan, edge, to: moment, calendar: grid.calendar)
            } else {
                book.moved(plan, toStart: moment, on: target, calendar: grid.calendar)
            }
        }
        drop = { interval in
            editing.changeTimes(of: plan, to: interval)
            editing.select(.planned(plan.id))
        }
    }

    private func beginCreating(at point: CGPoint, on day: Date, grid: TimelineGrid, model: ReportModel, editing: ReportEditing) {
        let book = model.book
        guard let anchor = grid.moments(at: point.y, on: day).first(where: {
            book.newInterval(from: $0, to: $0, calendar: grid.calendar) != nil
                || book.newPlannedInterval(from: $0, to: $0, calendar: grid.calendar) != nil
        }) else {
            NSSound.beep()
            return
        }
        intervalAt = { location in
            let moment = grid.moment(at: location.y, on: day, sameSideAs: anchor)
            // Up to a time in the future it is a plan, which may overlap anything.
            return book.newPlannedInterval(from: anchor, to: moment, calendar: grid.calendar)
                ?? book.newInterval(from: anchor, to: moment, calendar: grid.calendar)
        }
        drop = { editing.open(.create($0)) }
    }
}
