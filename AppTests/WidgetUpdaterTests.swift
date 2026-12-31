import Foundation
import Testing
@testable import TimetrackCore

/// What the app tells the widgets, and when it reloads them. Never through the user's real file or widgets.
@MainActor
struct WidgetUpdaterTests {
    @MainActor
    final class Widgets {
        var written: [WidgetSnapshot] = []
        var reloads = 0
        var writingFails = false
    }

    let app: TestApp
    let widgets = Widgets()
    let updater: WidgetUpdater

    init() throws {
        app = try TestApp()
        let book = app.book, widgets = widgets
        updater = WidgetUpdater(writeFile: {
            if widgets.writingFails { throw DiskFull() }
            widgets.written.append($0)
        }, reload: { widgets.reloads += 1 }) { book.widgetSnapshot(calendar: .timetrack, roundingGridMinutes: 15) }
    }

    private func state(of snapshot: WidgetSnapshot?) throws -> WidgetState {
        try #require(snapshot).state(at: app.clock.now, calendar: .timetrack)
    }

    // MARK: Reloading

    /// The file is written every minute as a sign of life, but macOS limits the reloads.
    @Test func passingTimeIsWrittenWithoutAReload() {
        updater.update()
        #expect(widgets.reloads == 1)
        for minute in 1...3 {
            app.clock.now = TestApp.at(15, minute)
            updater.update()
        }
        #expect(widgets.written.map(\.writtenAt) == (0...3).map { TestApp.at(15, $0) })
        #expect(widgets.reloads == 1)
    }

    @Test func everyChangeOfTheContentReloadsOnce() throws {
        updater.update()
        try app.book.submitInputLine("Read mail")
        updater.update()
        updater.update()
        #expect(widgets.reloads == 2)
        app.clock.now = TestApp.at(15, 30)
        try app.book.stopTracking()
        updater.update()
        updater.update()
        #expect(widgets.reloads == 3)
        #expect(widgets.written.count == 5)
    }

    @Test func whatCouldNotBeWrittenIsReloadedWithTheNextWrite() {
        widgets.writingFails = true
        updater.update()
        #expect(widgets.reloads == 0)
        widgets.writingFails = false
        updater.update()
        #expect(widgets.reloads == 1)
    }

    // MARK: Quitting

    @Test func quittingShowsTrackingAsStoppedWithItsTime() throws {
        updater.update()
        let running = try state(of: widgets.written.last)
        #expect(running.running?.activity == "Fix login")
        updater.updateForQuitting()
        let stopped = try state(of: widgets.written.last)
        #expect(stopped.running == nil)
        #expect(stopped.projects == running.projects)
        #expect(widgets.reloads == 2)
        // The store still tracks: the next launch ends it.
        #expect(app.book.runningTimeEntry != nil)
    }

    // MARK: The file

    private func withFile(_ body: (URL) throws -> Void) rethrows {
        let folder = URL.temporaryDirectory.appending(path: "WidgetUpdaterTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder.appending(path: "widgets.json"))
    }

    @Test func theWidgetsReadWhatTheAppWrote() throws {
        try withFile { url in
            #expect(WidgetFile.read(from: url) == nil)
            var snapshot = app.book.widgetSnapshot(calendar: .timetrack, roundingGridMinutes: 15)
            try WidgetFile.write(snapshot, to: url)
            #expect(WidgetFile.read(from: url) == snapshot)
            snapshot = snapshot.stopped(at: snapshot.writtenAt, calendar: .timetrack)
            try WidgetFile.write(snapshot, to: url)
            #expect(WidgetFile.read(from: url) == snapshot)
        }
    }

    @Test(arguments: ["", "{}", #"{"version": 2, "today": []}"#]) func aFileOfAnotherVersionIsNotRead(content: String) throws {
        try withFile { url in
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url)
            #expect(WidgetFile.read(from: url) == nil)
        }
    }

    @Test func withoutAHomeFolderWritingFails() {
        let snapshot = app.book.widgetSnapshot(calendar: .timetrack, roundingGridMinutes: 15)
        #expect(throws: CocoaError.self) { try WidgetFile.write(snapshot, to: nil) }
    }
}
