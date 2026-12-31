import AppKit
import SwiftUI

extension View {
    /// Click, double-click and context menu as in Outlook's calendar. The click acts at once, also when a second one follows.
    /// A button rather than tap gestures, so that VoiceOver and the keyboard reach it. VoiceOver's press does what a click
    /// does or, with `pressOpens`, what a double-click does; then "Select" is one of its actions.
    func calendarClicks(pressOpens: Bool = false, click: @escaping () -> Void, doubleClick: @escaping () -> Void,
                        @ViewBuilder menu: () -> some View) -> some View {
        Button {
            // Other events, such as the space bar, have no click count.
            if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount == 2 { doubleClick() } else { click() }
        } label: {
            self
        }
        .buttonStyle(CalendarItemStyle())
        .contextMenu(menuItems: menu)
        // Not through the button, which would look at the latest mouse click.
        .accessibilityAction { if pressOpens { doubleClick() } else { click() } }
        .accessibilityActions { if pressOpens { Button("Select", action: click) } }
    }

    /// A list row opened by a double-click, the space bar or VoiceOver's press. A single click does nothing. With `press`,
    /// the space bar and VoiceOver do that instead.
    func opensOnDoubleClick(press: (() -> Void)? = nil, _ open: @escaping () -> Void) -> some View {
        Button {
            guard let event = NSApp.currentEvent, event.type == .leftMouseUp else { return (press ?? open)() }
            if event.clickCount == 2 { open() }
        } label: {
            self
        }
        .buttonStyle(CalendarItemStyle())
        .accessibilityAction(.default, press ?? open)
    }
}

/// Shows the label as it is, also while pressed.
private struct CalendarItemStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

extension View {
    /// Selects the Days from this one to the one the pointer is dragged to. The Days fill an area of `size` in the
    /// coordinate space `daysCoordinateSpace`, in `rows` of equal height.
    func selectsDaysByDragging(from day: Date, rows: [[Date?]], size: CGSize, editing: ReportEditing) -> some View {
        simultaneousGesture(DragGesture(minimumDistance: 4, coordinateSpace: .named(daysCoordinateSpace)).onChanged { drag in
            if let last = Self.day(at: drag.location, rows: rows, size: size) { editing.selectDays(from: day, to: last) }
        })
    }

    /// The Day at a point; outside the Days, the nearest one in reading order.
    private static func day(at point: CGPoint, rows: [[Date?]], size: CGSize) -> Date? {
        guard let columns = rows.first?.count, columns > 0, size.width > 0, size.height > 0 else { return nil }
        let row = min(max(Int(point.y / size.height * CGFloat(rows.count)), 0), rows.count - 1)
        let column = min(max(Int(point.x / size.width * CGFloat(columns)), 0), columns - 1)
        let places = rows.flatMap(\.self), index = row * columns + column
        return places[index...].lazy.compactMap(\.self).first ?? places[..<index].lazy.compactMap(\.self).last
    }
}

let daysCoordinateSpace = "days"
