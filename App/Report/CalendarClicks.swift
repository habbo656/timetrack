import AppKit
import SwiftUI

extension View {
    /// Click, double-click and context menu as in Outlook's calendar. The click acts at once, also when a second one follows.
    /// A button rather than tap gestures, so that VoiceOver and the keyboard reach it.
    func calendarClicks(click: @escaping () -> Void, doubleClick: @escaping () -> Void,
                        @ViewBuilder menu: () -> some View) -> some View {
        Button {
            // Other events, such as the space bar, have no click count.
            if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount == 2 { doubleClick() } else { click() }
        } label: {
            self
        }
        .buttonStyle(CalendarItemStyle())
        .contextMenu(menuItems: menu)
    }
}

/// Shows the label as it is, also while pressed.
private struct CalendarItemStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
