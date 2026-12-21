import Foundation
import Testing
import TimetrackMockData

/// The prototype's Project management and settings on mock data.
struct ProjectManagementTests {
    let data = MockData.make(now: MockDataTests.date(2026, 12, 16, 15, 0))

    func project(_ name: String, in data: MockDataSet? = nil) throws -> MockProject {
        try #require((data ?? self.data).projects.first { $0.name == name })
    }

    @Test func aProjectIsCreatedWithNameDescriptionAndColour() throws {
        let saved = try data.savingProject(nil, name: " Orbit ", description: " Orbit Rollout ", colorHex: "#EF4444").get()

        let orbit = try project("Orbit", in: saved.data)
        #expect(orbit.id == saved.id)
        #expect(orbit.description == "Orbit Rollout")
        #expect(orbit.colorHex == "#EF4444")
        #expect(!orbit.isArchived)
        #expect(saved.data.parseActivity("Kickoff @orbit") == .success(ActivityInput(description: "Kickoff", projectID: orbit.id)))
    }

    @Test func changingAProjectKeepsItsIdentityAndHistory() throws {
        let acme = try project("Acme")
        let saved = try data.savingProject(acme.id, name: "Apex", description: "", colorHex: "#EF4444").get()

        #expect(saved.id == acme.id)
        #expect(try project("Apex", in: saved.data).description == nil)
        #expect(saved.data.projects.count == data.projects.count)
        #expect(saved.data.hasTimeEntries(projectID: acme.id))
    }

    @Test(arguments: [
        ("", ProjectNameError.empty), ("  ", .empty), ("@", .empty),
        ("Acme Portal", .containsWhitespace), ("internal", .taken), ("LEGACY", .taken),
    ])
    func invalidNamesAreRefused(name: String, error: ProjectNameError) throws {
        let acme = try project("Acme")
        #expect(data.projectNameError(name, for: acme.id) == error)
        #expect(throws: error) { try data.savingProject(acme.id, name: name, description: "", colorHex: "#EF4444").get() }
    }

    @Test func aNameMayBeTypedAsInTheInputLineAndKeepItsOwn() throws {
        let acme = try project("Acme")
        let saved = try data.savingProject(acme.id, name: "@ACME", description: "", colorHex: acme.colorHex).get()
        #expect(try project("ACME", in: saved.data).id == acme.id)
    }

    @Test func archivingHidesAProjectFromCompletionAndUnarchivingBringsItBack() throws {
        let acme = try project("Acme")
        let archived = data.settingProject(acme.id, archived: true)
        #expect(archived.projectCompletions(for: "@ac").isEmpty)
        #expect(archived.timeEntries == data.timeEntries)
        #expect(archived.settingProject(acme.id, archived: false).projectCompletions(for: "@ac").map { $0.name } == ["Acme"])
    }

    @Test func onlyAProjectWithoutTimeEntriesCanBeDeleted() throws {
        let acme = try project("Acme")
        #expect(data.deletingProject(acme.id).projects == data.projects)

        let saved = try data.savingProject(nil, name: "Orbit", description: "", colorHex: "#EF4444").get()
        #expect(!saved.data.hasTimeEntries(projectID: saved.id))
        #expect(saved.data.deletingProject(saved.id).projects == data.projects)
    }

    // MARK: Settings

    @Test func aDayOffIsMarkedOncePerDayAndCleared() {
        let noon = MockDataTests.date(2026, 12, 24, 12, 0), day = MockDataTests.date(2026, 12, 24, 0, 0)
        let marked = data.settingDayOff(noon, true).settingDayOff(day, true)
        #expect(marked.daysOff.filter { $0 == day }.count == 1)
        #expect(marked.settingDayOff(noon, false).daysOff == data.daysOff)
    }

    /// Defaults from spec #5.
    @Test func settingsStartWithTheSpecifiedDefaults() {
        let settings = MockSettings()
        #expect(settings.inactivityMinutes == 10)
        #expect(settings.shortAwayMinutes == 5)
        #expect(settings.isReminderOn)
        #expect(settings.reminderDelayMinutes == 10)
        #expect(settings.reminderIntervalMinutes == 30)
        #expect(settings.roundingGridMinutes == 15)
        #expect(MockSettings.roundingGrids == [1, 5, 6, 10, 15, 30, 60])
        #expect(settings.summaryLanguage == .english)
        #expect(settings.menuBarDisplay == .iconOnly)
        #expect(settings.showsWeekend)
        #expect(settings.launchesAtLogin)
        #expect(!settings.summaryPrompt.isEmpty)
    }
}
