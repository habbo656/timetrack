import Foundation
import Testing
import TimetrackCore
import TimetrackDemoData

/// The tests must never reach the user's data, settings or login items.
@MainActor
struct IsolationTests {
    @Test func everyRunIsIsolated() throws {
        try #require(LaunchOptions.usesIsolatedStore)
        // Holds the demo Projects, not the user's.
        #expect(Set(ProjectBook.openForApp().projects.map(\.id)) == Set(DemoData.demoProjects.map(\.id)))
    }

    /// Otherwise `UserDefaults.standard` would be the user's settings.
    @Test func testsRunOutsideTheApp() {
        #expect(Bundle.main.bundleIdentifier != "de.habbo656.timetrack")
    }
}
