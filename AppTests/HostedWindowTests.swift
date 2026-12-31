import AppKit
import SwiftUI
import Testing
@testable import TimetrackCore

/// Whether AppKit asks before the user closes the Projects window: the window's own `windowShouldClose(_:)` counts only as
/// long as nothing, such as SwiftUI, sets a delegate that has one. The window stays off the screen.
@MainActor
struct HostedWindowTests {
    /// The red button, and what ⌘W sends.
    enum Way: CaseIterable { case button, shortcut }

    let app: TestApp
    let projects: ProjectsModel
    let window: NSWindow

    init() throws {
        app = try TestApp()
        let projects = ProjectsModel(store: app.store) { nil }
        self.projects = projects
        window = HostedWindowController(title: "Projects", name: "HostedWindowTests", mayClose: { projects.mayClose() }) {
            ProjectsView(model: projects)
        }.makeWindow()
        window.layoutIfNeeded()
    }

    /// Returns whether the window closed.
    private func close(_ way: Way) throws -> Bool {
        var closed = false
        let observer = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: nil) { _ in
            MainActor.assumeIsolated { closed = true }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        switch way {
        case .button: try #require(window.standardWindowButton(.closeButton)).performClick(nil)
        case .shortcut: window.performClose(nil)
        }
        return closed
    }

    @Test(arguments: Way.allCases)
    func unsavedChangesKeepTheWindowOpen(way: Way) throws {
        try #require(projects.form).name = "Acme2"
        projects.answerForTests = .cancel
        #expect(try !close(way))
        #expect(projects.form?.name == "Acme2")
    }

    @Test(arguments: Way.allCases)
    func withoutChangesTheWindowCloses(way: Way) throws {
        #expect(try close(way))
    }
}
