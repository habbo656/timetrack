import AppKit
import SwiftUI

@main
struct TimetrackApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Menu-bar-only app (LSUIElement): AppKit opens the windows on demand. The main menu shows while one is open;
        // its Settings item opens the app's own window instead of this empty scene.
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { appDelegate.openSettings() }.keyboardShortcut(",")
                }
            }
    }
}
