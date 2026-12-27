import Foundation
import Testing
import TimetrackCore

/// When the introduction opens by itself (#81).
@MainActor
struct IntroductionTests {
    @Test func isDueInAnEmptyStore() throws {
        #expect(try ProjectBook(inMemory: true).isIntroductionDue)
    }

    @Test func isNotDueForAUserWithProjects() throws {
        let book = try ProjectBook(inMemory: true)
        _ = try book.createProject(name: "Acme", description: "", colorHex: "#3B82F6")
        #expect(!book.isIntroductionDue)
    }

    @Test func isNotDueForAUserWithTimeEntries() throws {
        let book = try ProjectBook(inMemory: true)
        _ = try book.start("Fix login", project: nil)
        #expect(!book.isIntroductionDue)
    }

    @Test func opensOnlyOnceEvenWhenSkipped() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let book = try ProjectBook(url: url)
            #expect(book.isIntroductionDue)
            try book.introductionShown()
        }
        #expect(try !ProjectBook(url: url).isIntroductionDue)
    }
}
