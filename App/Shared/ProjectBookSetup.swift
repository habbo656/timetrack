import AppKit
import TimetrackCore
import TimetrackMockData

extension ProjectBook {
    /// The Project store the app runs on (docs/adr/0006): the persistent one in Application Support,
    /// or an isolated in-memory one for snapshot and `--now` runs. Seeded with the demo Projects while empty.
    /// Its clock is the app's, pinned by `--now`.
    static func openForApp() -> ProjectBook {
        let book: ProjectBook
        if LaunchOptions.usesIsolatedStore {
            book = try! ProjectBook(inMemory: true, clock: { LaunchOptions.now })
        } else {
            do {
                book = try ProjectBook(url: storeURL(), clock: { LaunchOptions.now })
            } catch {
                quitBecauseTheStoreCannotBeOpened(error)
            }
        }
        book.seedDemoProjectsIfEmpty()
        return book
    }

    /// Starts `activity` as if at `start`, for the isolated store of snapshot runs, so the menu bar
    /// shows the mock Time Entry running.
    func seedRunning(_ description: String, projectID: UUID?, since start: Date) {
        let clock = self.clock
        defer { self.clock = clock }
        self.clock = { start }
        _ = try? self.start(description, project: projectID.flatMap(project))
    }

    /// `~/Library/Application Support/Timetrack/Timetrack.store`, backed up by Time Machine.
    private static func storeURL() throws -> URL {
        let directory = URL.applicationSupportDirectory.appending(path: "Timetrack", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "Timetrack.store")
    }

    /// Tells the user and quits: working on without the store would lose every change at quit (docs/adr/0006).
    private static func quitBecauseTheStoreCannotBeOpened(_ error: any Error) -> Never {
        NSLog("Timetrack: cannot open the store: \(error)")
        NSApplication.shared.activate()
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = String(localized: "Timetrack cannot open its data.", comment: "Alert title when the store cannot be opened")
        alert.informativeText = String(
            localized: "Timetrack quits so that no changes are lost. Details: \(error.localizedDescription)",
            comment: "Alert text when the store cannot be opened; the argument is the system's error message")
        alert.addButton(withTitle: String(localized: "Quit", comment: "Button that quits Timetrack"))
        alert.runModal()
        exit(1)
    }

    /// The mock history (until #21) refers to the demo Projects by their fixed ids.
    private func seedDemoProjectsIfEmpty() {
        guard projects.isEmpty else { return }
        for demo in MockData.demoProjects {
            do {
                let project = try createProject(id: demo.id, name: demo.name, description: demo.description, colorHex: demo.colorHex)
                if demo.isArchived { try archive(project) }
            } catch {
                NSLog("Timetrack: cannot seed the demo Project \(demo.name): \(error)")
            }
        }
    }
}
