import Foundation
import Testing
import TimetrackCore

/// Settings persisted in the store like all other data (docs/adr/0001; ticket #16: the menu bar display).
@MainActor
struct SettingsTests {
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

    @Test func launchAtLoginIsOnByDefaultAndPersists() throws {
        let url = URL.temporaryDirectory.appending(path: "SettingsTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let book = try ProjectBook(url: url)
            #expect(book.launchesAtLogin)
            try book.setLaunchesAtLogin(false)
        }
        let reopened = try ProjectBook(url: url)
        #expect(!reopened.launchesAtLogin)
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

    @Test func onlyTheOfferedGridsAreStored() throws {
        let book = try ProjectBook(inMemory: true)
        #expect(ProjectBook.roundingGrids == [1, 5, 6, 10, 15, 30, 60])
        try book.setRoundingGridMinutes(30)
        try book.setRoundingGridMinutes(7)
        #expect(book.roundingGridMinutes == 30)
    }
}
