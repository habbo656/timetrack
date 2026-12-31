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

    @Test(arguments: [nil, "yesterday", "2026-12-16", "2026-12-16T15:00:40"]) func theClockIsAlwaysCutToTheMinute(value: String?) {
        let present = TestApp.at(9, 30).addingTimeInterval(12.5)
        #expect(LaunchOptions.now(pinnedTo: value, present: present) == (value?.hasSuffix(":40") == true ? TestApp.at(15) : TestApp.at(9, 30)))
    }

    /// Otherwise `UserDefaults.standard` would be the user's settings.
    @Test func testsRunOutsideTheApp() {
        #expect(Bundle.main.bundleIdentifier != "de.habbo656.timetrack")
    }
}
