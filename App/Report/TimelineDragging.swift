import AppKit
import SwiftUI
import TimetrackCore
import TimetrackMockData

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

    func height(from start: Date, to end: Date, on day: Date) -> CGFloat {
        let hours = calendar.clockRange(from: start, to: end, on: day)
        return max(CGFloat(hours.upperBound - hours.lowerBound) * hourHeight, 16)
    }

    /// Two in the hour the clocks repeat, the earlier first.
    func moments(at y: CGFloat, on day: Date) -> [Date] {
        calendar.moments(atClockHours: Double(y / hourHeight), on: day)
    }

    /// In the hour the clocks repeat, the one on the same side of the change as `reference`.
    func moment(at y: CGFloat, on day: Date, sameSideAs reference: Date) -> Date {
        calendar.moment(atClockHours: Double(y / hourHeight), on: day, sameSideAs: reference)
    }

    /// Whether the block gets only the right half of the Day's column: in the hour the clocks repeat, it would cover an
    /// earlier one.
    func isHalfWidth(_ segment: EntrySegment, among segments: [EntrySegment], on day: Date) -> Bool {
        guard calendar.nextDay(after: day).timeIntervalSince(day) > 24 * 3600 else { return false }
        let start = calendar.clockHours(of: segment.start, on: day)
        return segments.contains {
            $0.end <= segment.start && calendar.clockRange(from: $0.start, to: $0.end, on: day).upperBound > start
        }
    }

    func isInRightHalf(_ point: CGPoint) -> Bool {
        let column = (width - gutterWidth) / CGFloat(days.count)
        return (point.x - gutterWidth).truncatingRemainder(dividingBy: column) >= column / 2
    }
}

extension EntrySegment {
    /// The edge grabbed at `y` in this segment's block of `height`; `nil` for its inside, for a cut at midnight and for
    /// the end of the running Time Entry.
    func edge(at y: CGFloat, height: CGFloat) -> TimeEntryEdge? {
        let reach = min(6, height / 4)
        if y < reach, start == entry.start { return .start }
        if y > height - reach, end == entry.end { return .end }
        return nil
    }
}

/// One drag in the Timeline: changes a Time Entry's start or end, moves it or creates one. The core decides where it
/// may go; nothing is stored before the release.
@MainActor
@Observable
final class TimelineDragging {
    /// The dragged part of a Time Entry; `nil` without a drag and while dragging over empty space.
    private(set) var segment: EntrySegment?
    /// The times on release; `nil` without a drag.
    private(set) var interval: DateInterval?
    /// The clicks of a drag's release do not count.
    @ObservationIgnored private(set) var suppressesClicks = false

    /// From the first movement to the release, also when nothing can be dragged or after Esc.
    @ObservationIgnored private var isPointerDown = false
    @ObservationIgnored private var intervalAt: ((CGPoint) -> DateInterval?)?
    @ObservationIgnored private var drop: ((DateInterval) -> Void)?
    @ObservationIgnored private var escapeMonitor: Any?

    func drag(from start: CGPoint, to point: CGPoint, grid: TimelineGrid, model: ReportPrototypeModel, editing: ReportEditing) {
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
        interval = nil
        intervalAt = nil
        drop = nil
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
    }

    // MARK: Internals

    private static let escapeKeyCode: UInt16 = 53

    private func begin(at point: CGPoint, grid: TimelineGrid, model: ReportPrototypeModel, editing: ReportEditing) {
        guard let day = grid.day(at: point) else { return }
        // The last one is drawn on top.
        let segments = model.segments(on: day)
        let grabbed = segments.last { segment in
            let top = grid.offset(of: segment.start, on: day)
            return top <= point.y && point.y <= top + grid.height(from: segment.start, to: segment.end, on: day)
                && (grid.isInRightHalf(point) || !grid.isHalfWidth(segment, among: segments, on: day))
        }
        if let grabbed {
            let y = point.y - grid.offset(of: grabbed.start, on: day)
            if let edge = grabbed.edge(at: y, height: grid.height(from: grabbed.start, to: grabbed.end, on: day)) {
                guard editing.store.requestEdit() else { return }
                beginResizing(grabbed, edge, at: point, grid: grid, model: model, editing: editing)
            } else {
                guard let entry = model.book.timeEntry(grabbed.entry.id), model.book.canMove(entry, calendar: grid.calendar),
                      editing.store.requestEdit() else { return }
                beginMoving(grabbed, grabbedAt: y, grid: grid, model: model, editing: editing)
            }
            segment = grabbed
        } else {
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
                               model: ReportPrototypeModel, editing: ReportEditing) {
        let id = segment.entry.id, book = model.book
        let edgeTime = edge == .start ? segment.start : segment.end
        let edgeOffset = grid.offset(of: edgeTime, on: segment.day)
        intervalAt = { location in
            guard let entry = book.timeEntry(id) else { return nil }
            let moment = grid.moment(at: edgeOffset + location.y - point.y, on: segment.day, sameSideAs: edgeTime)
            let time = book.draggedTime(of: edge, of: entry, to: moment)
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

    private func beginMoving(_ segment: EntrySegment, grabbedAt y: CGFloat, grid: TimelineGrid, model: ReportPrototypeModel,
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

    private func beginCreating(at point: CGPoint, on day: Date, grid: TimelineGrid, model: ReportPrototypeModel, editing: ReportEditing) {
        let book = model.book
        guard let anchor = grid.moments(at: point.y, on: day).first(where: {
            book.newInterval(from: $0, to: $0, calendar: grid.calendar) != nil
        }) else {
            NSSound.beep()
            return
        }
        intervalAt = { location in
            book.newInterval(from: anchor, to: grid.moment(at: location.y, on: day, sameSideAs: anchor), calendar: grid.calendar)
        }
        drop = { editing.open(.create($0)) }
    }
}
