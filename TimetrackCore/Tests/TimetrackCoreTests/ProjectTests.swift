import Foundation
import Testing
import TimetrackCore

/// Project lifecycle rules (spec #5, stories 34–38; docs/adr/0004) through the public API, on an in-memory store.
@MainActor
struct ProjectTests {
    let book = try! ProjectBook(inMemory: true, clock: { ProjectTests.monday })

    @Test func createdProjectIsListed() throws {
        let project = try book.createProject(name: "Acme", description: "Acme Portal", colorHex: "#3B82F6")

        #expect(book.projects.map { $0.name } == ["Acme"])
        #expect(project.descriptionText == "Acme Portal")
        #expect(project.colorHex == "#3B82F6")
        #expect(project.isArchived == false)
        #expect(book.project(project.id)?.name == "Acme")
    }

    @Test func projectKeepsTheIdItWasCreatedWith() throws {
        let id = UUID()
        try book.createProject(id: id, name: "Acme", description: nil, colorHex: "#3B82F6")
        #expect(book.project(id)?.name == "Acme")
    }

    @Test func nameIsASingleWord() {
        #expect(throws: ProjectError.nameContainsWhitespace) {
            try book.createProject(name: "Acme Portal", description: nil, colorHex: "#3B82F6")
        }
        #expect(throws: ProjectError.emptyName) {
            try book.createProject(name: "  ", description: nil, colorHex: "#3B82F6")
        }
        #expect(book.nameError("@", for: nil) == .emptyName)
        #expect(book.projects.isEmpty)
    }

    @Test func nameIsStoredWithoutSurroundingSpacesOrAt() throws {
        let project = try book.createProject(name: " @Acme ", description: "  ", colorHex: "#3B82F6")
        #expect(project.name == "Acme")
        #expect(project.descriptionText == nil)
    }

    @Test func namesAreUniqueIgnoringCase() throws {
        try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        #expect(throws: ProjectError.nameTaken) {
            try book.createProject(name: "acme", description: nil, colorHex: "#10B981")
        }
        #expect(book.projects.count == 1)
    }

    @Test func renameFollowsTheNameRules() throws {
        let acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        try book.createProject(name: "Website", description: nil, colorHex: "#F59E0B")

        #expect(throws: ProjectError.nameContainsWhitespace) { try book.rename(acme, to: "Acme Portal") }
        #expect(throws: ProjectError.nameTaken) { try book.rename(acme, to: "WEBSITE") }
        try book.rename(acme, to: "ACME") // its own name in another case is fine
        #expect(acme.name == "ACME")
    }

    @Test func colourAndDescriptionChange() throws {
        let acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        try book.recolor(acme, to: "#EF4444")
        try book.changeDescription(of: acme, to: "Acme Portal")

        #expect(acme.colorHex == "#EF4444")
        #expect(acme.descriptionText == "Acme Portal")
        try book.changeDescription(of: acme, to: "")
        #expect(acme.descriptionText == nil)
    }

    @Test func updateChangesNameDescriptionAndColourTogether() throws {
        let acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        try book.update(acme, name: "AcmeCorp", description: "Acme Portal", colorHex: "#EF4444")

        #expect(acme.name == "AcmeCorp")
        #expect(acme.descriptionText == "Acme Portal")
        #expect(acme.colorHex == "#EF4444")
    }

    @Test func refusedUpdateChangesNothing() throws {
        let acme = try book.createProject(name: "Acme", description: "Acme Portal", colorHex: "#3B82F6")
        #expect(throws: ProjectError.nameContainsWhitespace) {
            try book.update(acme, name: "Acme Corp", description: "Other", colorHex: "#EF4444")
        }
        #expect(acme.name == "Acme")
        #expect(acme.descriptionText == "Acme Portal")
        #expect(acme.colorHex == "#3B82F6")
    }

    @Test func archivedProjectsAreNotOfferedForAutocompleteButStayListed() throws {
        let acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        let legacy = try book.createProject(name: "Legacy", description: nil, colorHex: "#8B5CF6")
        try book.archive(legacy)

        #expect(book.autocompleteProjects.map { $0.name } == ["Acme"])
        #expect(book.projects.map { $0.name } == ["Acme", "Legacy"])
        #expect(legacy.isArchived)

        try book.unarchive(legacy)
        #expect(book.autocompleteProjects.map { $0.name } == ["Acme", "Legacy"])
        _ = acme
    }

    @Test func archivedProjectNameStaysTaken() throws {
        let legacy = try book.createProject(name: "Legacy", description: nil, colorHex: "#8B5CF6")
        try book.archive(legacy)
        #expect(throws: ProjectError.nameTaken) {
            try book.createProject(name: "legacy", description: nil, colorHex: "#3B82F6")
        }
    }

    static let monday = Date(timeIntervalSinceReferenceDate: 819_999_960) // on a full minute

    @Test func projectWithoutTimeEntriesIsDeleted() throws {
        let acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        try book.delete(acme)
        #expect(book.projects.isEmpty)
        // Its name is free again.
        try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
    }

    @Test func projectWithTimeEntriesIsNotDeleted() throws {
        let acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        try book.start("Checkout API", project: acme)

        #expect(book.hasTimeEntries(acme))
        #expect(throws: ProjectError.hasTimeEntries) { try book.delete(acme) }
        #expect(book.projects.map { $0.name } == ["Acme"])
    }

    @Test func archivedProjectKeepsItsTimeEntries() throws {
        let acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        let entry = try book.start("Checkout API", project: acme)
        try book.archive(acme)

        #expect(entry.activity?.project?.name == "Acme")
        #expect(entry.activity?.descriptionText == "Checkout API")
        #expect(entry.start == Self.monday)
        #expect(entry.end == nil)
    }

    @Test func startingAnActivityWithoutProjectLeavesProjectsDeletable() throws {
        let acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
        try book.start("Email", project: nil)

        #expect(!book.hasTimeEntries(acme))
        try book.delete(acme)
    }

    @Test func projectsPersistAcrossReopening() throws {
        let url = URL.temporaryDirectory.appending(path: "ProjectTests-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let book = try ProjectBook(url: url)
            let acme = try book.createProject(name: "Acme", description: nil, colorHex: "#3B82F6")
            let legacy = try book.createProject(name: "Legacy", description: nil, colorHex: "#8B5CF6")
            try book.rename(acme, to: "AcmeCorp")
            try book.recolor(acme, to: "#EF4444")
            try book.changeDescription(of: acme, to: "Acme Portal")
            try book.archive(legacy)
        }
        let reopened = try ProjectBook(url: url)
        let projects = reopened.projects
        #expect(projects.map { $0.name } == ["AcmeCorp", "Legacy"])
        #expect(projects.map { $0.colorHex } == ["#EF4444", "#8B5CF6"])
        #expect(projects.map { $0.descriptionText } == ["Acme Portal", nil])
        #expect(projects.map { $0.isArchived } == [false, true])
    }
}
