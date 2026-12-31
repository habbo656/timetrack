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

    @Test func onlyTheUserMayReadAndWriteTheFile() throws {
        func permissions(_ url: URL) throws -> Int? {
            try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))[.posixPermissions] as? Int
        }
        let snapshot = app.book.widgetSnapshot(calendar: .timetrack, roundingGridMinutes: 15)
        try withFile { url in
            let folder = url.deletingLastPathComponent()
            try WidgetFile.write(snapshot, to: url)
            #expect(try permissions(folder) == 0o700)
            #expect(try permissions(url) == 0o600)
            // As an earlier version left them.
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path(percentEncoded: false))
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path(percentEncoded: false))
            try WidgetFile.write(snapshot, to: url)
            #expect(try permissions(folder) == 0o700)
            #expect(try permissions(url) == 0o600)
            #expect(WidgetFile.read(from: url) == snapshot)
        }
    }

    @Test func aHugeFileIsNotRead() throws {
        try withFile { url in
            try WidgetFile.write(app.book.widgetSnapshot(calendar: .timetrack, roundingGridMinutes: 15), to: url)
            // Spaces at the end leave the JSON valid.
            var data = try Data(contentsOf: url)
            data.append(Data(repeating: 0x20, count: WidgetFile.maximumBytes - data.count))
            try data.write(to: url)
            #expect(WidgetFile.read(from: url) != nil)
            data.append(0x20)
            try data.write(to: url)
            #expect(WidgetFile.read(from: url) == nil)
        }
    }

    /// Without the check, the widgets would crash or show nonsense.
    @Test(arguments: [("roundingGridMinutes", 0.0), ("roundingGridMinutes", -15), ("roundingGridMinutes", 7), ("writtenAt", 1e300),
                      ("day", -1e300), ("finished", -1), ("finished", 1501), ("targets", -1), ("targets", 1441), ("running", 1e300)])
    func impossibleValuesAreNotRead(key: String, value: Double) throws {
        try withFile { url in
            try WidgetFile.write(app.book.widgetSnapshot(calendar: .timetrack, roundingGridMinutes: 15), to: url)
            var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            switch key {
            case "finished", "targets":
                var items = try #require(json[key] as? [[String: Any]])
                try #require(!items.isEmpty)
                items[0]["minutes"] = Int(value)
                json[key] = items
            case "running":
                var running = try #require(json[key] as? [String: Any])
                running["start"] = value
                json[key] = running
            default: json[key] = value
            }
            let data = try JSONSerialization.data(withJSONObject: json)
            // It is the value that is refused, not the format.
            _ = try JSONDecoder().decode(WidgetSnapshot.self, from: data)
            try data.write(to: url)
            #expect(WidgetFile.read(from: url) == nil)
        }
    }

    @Test func withoutAHomeFolderWritingFails() {
        let snapshot = app.book.widgetSnapshot(calendar: .timetrack, roundingGridMinutes: 15)
        #expect(throws: CocoaError.self) { try WidgetFile.write(snapshot, to: nil) }
    }
}
