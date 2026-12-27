import Foundation
import Testing
@testable import TimetrackCore
import TimetrackMockData

@MainActor
struct IntroductionModelTests {
    let app: TestApp

    init() throws { app = try TestApp() }

    private func introduction(allows: Bool = true, close: @escaping () -> Void = {}) -> IntroductionModel {
        IntroductionModel(store: app.store, openInputLine: {}, requestNotifications: { allows }, close: close)
    }

    @Test func theStepsFollowEachOtherAndTheLastOneCloses() {
        var closed = 0
        let introduction = introduction { closed += 1 }
        introduction.back()
        #expect(introduction.isFirst)
        for step in IntroductionModel.Step.allCases {
            #expect(introduction.step == step)
            #expect(closed == 0)
            introduction.next()
        }
        #expect(closed == 1)
        introduction.back()
        #expect(introduction.step == .start)
        introduction.restart()
        #expect(introduction.step == .welcome)
    }

    @Test func onlyUnusedProjectsOfThisRunCanBeRemoved() throws {
        let introduction = introduction()
        #expect(introduction.projects.map(\.name) == ["Acme", "Website"])
        #expect(introduction.projects.allSatisfy { !introduction.canRemove($0) })
        try introduction.createProject(named: "Internal")
        let created = try #require(introduction.projects.last)
        #expect(introduction.canRemove(created))
        app.store.start(description: "Plan", projectID: created.id)
        #expect(!introduction.canRemove(created))
        #expect(introduction.runningActivity == "Plan @Internal")

        try introduction.createProject(named: "Other")
        try introduction.remove(try #require(introduction.projects.last))
        #expect(introduction.projects.map(\.name) == ["Acme", "Website", "Internal"])
        introduction.restart()
        #expect(introduction.createdProjects.isEmpty)
    }

    @Test(arguments: [true, false])
    func theAnswerAboutNotificationsIsShown(allows: Bool) async {
        let introduction = introduction(allows: allows)
        introduction.askForNotifications()
        #expect(await waitUntil { introduction.notifications == (allows ? .allowed : .denied) })
    }
}
