import AppKit
import SwiftUI

@main
struct TimetrackApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Menu-bar-only app (LSUIElement): windows are opened on demand by later tickets.
        Settings { EmptyView() }
    }
}
