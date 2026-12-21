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

