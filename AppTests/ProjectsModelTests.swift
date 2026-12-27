import Foundation
import Testing
@testable import TimetrackCore
import TimetrackMockData

@MainActor
struct ProjectsModelTests {
    let app: TestApp
    let projects: ProjectsModel

    init() throws {
        app = try TestApp()
        projects = ProjectsModel(store: app.store) { nil }
    }

    @Test func opensOnTheFirstProjectWithoutChanges() {
        #expect(projects.shown == .project(app.acme))
        #expect(!projects.hasUnsavedChanges)
        #expect(projects.mayClose())
        #expect(projects.mayQuit())
        projects.selection = .project(app.website)
        #expect(projects.form?.name == "Website")
    }

    @Test func cancellingKeepsTheFormAndItsChanges() throws {
        try #require(projects.form).name = "Acme2"
        projects.answerForTests = .cancel
        projects.selection = .project(app.website)
        #expect(projects.selection == .project(app.acme))
        #expect(projects.shown == .project(app.acme))
        #expect(!projects.mayClose())
        #expect(projects.form?.name == "Acme2")
    }

    @Test func discardingShowsTheNextProjectAndStoresNothing() throws {
        try #require(projects.form).name = "Acme2"
        projects.answerForTests = .discard
        projects.selection = .project(app.website)
        #expect(projects.shown == .project(app.website))
        #expect(app.store.data.project(app.acme)?.name == "Acme")
    }

    @Test func savingShowsTheNextProject() throws {
        try #require(projects.form).name = "Acme2"
        projects.answerForTests = .save
        projects.selection = .project(app.website)
        #expect(projects.shown == .project(app.website))
        #expect(app.store.data.project(app.acme)?.name == "Acme2")
    }

    @Test(arguments: ["Website", "Two words", ""])
    func aRefusedNameKeepsTheForm(name: String) throws {
        try #require(projects.form).name = name
        projects.answerForTests = .save
        projects.selection = .new
        #expect(projects.selection == .project(app.acme))
        #expect(projects.form?.name == name)
        #expect(app.store.data.project(app.acme)?.name == "Acme")
    }

    @Test func aFailedSaveKeepsTheForm() throws {
        try #require(projects.form).name = "Acme2"
        projects.answerForTests = .save
        app.whileSavingFails { projects.selection = .project(app.website) }
        #expect(projects.selection == .project(app.acme))
        #expect(projects.form?.name == "Acme2")
        #expect(projects.form?.commandNotice == "The change could not be saved.")
        #expect(projects.save())
        #expect(projects.form?.commandNotice == nil)
    }

    @Test func aNewProjectIsSelectedOnceSaved() throws {
        projects.selection = .new
        #expect(!projects.hasUnsavedChanges)
        try #require(projects.form).name = "@Internal "
        #expect(projects.hasUnsavedChanges)
        #expect(projects.save())
        let id = try #require(app.store.data.projects.first { $0.name == "Internal" }).id
        #expect(projects.selection == .project(id))
        #expect(!projects.hasUnsavedChanges)
    }
}
