import Foundation
import Testing
import TimetrackCore

/// Settings persisted in the store like all other data (docs/adr/0001; ticket #16: the menu bar display).
@MainActor
struct SettingsTests {
    /// Defaults from spec #5; the app defines none of its own except the menu bar display.
    @Test func aNewStoreHasTheSpecifiedDefaults() throws {
        let book = try ProjectBook(inMemory: true)
        #expect(!book.launchesAtLogin)
        #expect(book.inactivityMinutes == 10)
        #expect(book.shortAwayMinutes == 5)
        #expect(book.isReminderOn)
        #expect(book.reminderDelayMinutes == 10)
        #expect(book.reminderIntervalMinutes == 30)
        #expect(book.roundingGridMinutes == 15)
        #expect(book.showsWeekend)
        #expect(book.showsCalendarEvents)
        #expect(book.gapLimitMinutes == 15)
        #expect(!book.tracksMeetings)
    }

    @Test func menuBarDisplayIsUnsetInANewStore() throws {
        let book = try ProjectBook(inMemory: true)
        #expect(book.menuBarDisplay == nil)
    }

    @Test func menuBarDisplayPersistsAcrossReopening() throws {
        let url = URL.temporaryDirectory.appending(path: "SettingsTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let book = try ProjectBook(url: url)
            try book.setMenuBarDisplay("duration")
            try book.setMenuBarDisplay("total")
        }
        let reopened = try ProjectBook(url: url)
        #expect(reopened.menuBarDisplay == "total")
    }

    @Test func launchAtLoginStaysOffForANewUserWhoDoesNotAgree() throws {
        let url = URL.temporaryDirectory.appending(path: "SettingsTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let book = try ProjectBook(url: url)
            try book.introductionShown()
            #expect(!book.launchesAtLogin)
            _ = try book.createProject(name: "Acme", description: "", colorHex: "#3B82F6")
            _ = try book.start("Fix login", project: nil)
            #expect(!book.launchesAtLogin)
        }
        #expect(try !ProjectBook(url: url).launchesAtLogin)
    }

    @Test func theIntroductionKeepsALoginItemThatIsAlreadyOn() throws {
        let book = try ProjectBook(inMemory: true)
        try book.setLaunchesAtLogin(true)
        #expect(book.isIntroductionDue)
        try book.introductionShown()
        #expect(book.launchesAtLogin)
    }

    @Test func launchAtLoginPersists() throws {
        let url = URL.temporaryDirectory.appending(path: "SettingsTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let book = try ProjectBook(url: url)
            try book.introductionShown()
            try book.setLaunchesAtLogin(true)
        }
        let reopened = try ProjectBook(url: url)
        #expect(reopened.launchesAtLogin)
        try reopened.setLaunchesAtLogin(false)
        #expect(try !ProjectBook(url: url).launchesAtLogin)
    }
}


/// The Report's settings (ticket #21).
@MainActor
struct ReportSettingsTests {
    @Test func defaultsAreTheWeekendShownAndAFifteenMinuteGrid() throws {
        let book = try ProjectBook(inMemory: true)
        #expect(book.showsWeekend)
        #expect(book.roundingGridMinutes == 15)
    }

    @Test func theGapLimitIsFifteenMinutesByDefaultAndPersists() throws {
        let url = URL.temporaryDirectory.appending(path: "SettingsTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let book = try ProjectBook(url: url)
            #expect(book.gapLimitMinutes == 15)
            try book.setGapLimitMinutes(30)
        }
        let reopened = try ProjectBook(url: url)
        #expect(reopened.gapLimitMinutes == 30)
    }

    @Test func showWeekendAndRoundingGridPersistAcrossReopening() throws {
        let url = URL.temporaryDirectory.appending(path: "SettingsTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let book = try ProjectBook(url: url)
            try book.setShowsWeekend(false)
            try book.setRoundingGridMinutes(30)
        }
        let reopened = try ProjectBook(url: url)
        #expect(!reopened.showsWeekend)
        #expect(reopened.roundingGridMinutes == 30)
    }

    /// Ticket #157.
    @Test func showCalendarEventsPersistsAcrossReopening() throws {
        let url = URL.temporaryDirectory.appending(path: "SettingsTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let book = try ProjectBook(url: url)
            try book.setShowsCalendarEvents(false)
        }
        let reopened = try ProjectBook(url: url)
        #expect(!reopened.showsCalendarEvents)
        try reopened.setShowsCalendarEvents(true)
        #expect(try ProjectBook(url: url).showsCalendarEvents)
    }

    @Test func onlyTheOfferedGridsAreStored() throws {
        let book = try ProjectBook(inMemory: true)
        #expect(ProjectBook.roundingGrids == [1, 5, 6, 10, 15, 30, 60])
        try book.setRoundingGridMinutes(30)
        try book.setRoundingGridMinutes(7)
        #expect(book.roundingGridMinutes == 30)
    }
}
