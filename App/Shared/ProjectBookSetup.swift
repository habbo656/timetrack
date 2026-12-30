import AppKit
import TimetrackCore
import TimetrackDemoData

extension ProjectBook {
    /// The Project store the app runs on (docs/adr/0006): the persistent one in Application Support,
    /// or an in-memory one for isolated runs (`LaunchOptions.usesIsolatedStore`), seeded with the demo Projects.
    /// The isolated store's clock is pinned by `--now`; the persistent one runs on the exact time, not `LaunchOptions.now`,
    /// which is cut to the minute and would make the reminder and inactivity up to a minute late.
    static func openForApp() -> ProjectBook {
        let book: ProjectBook
        if LaunchOptions.usesIsolatedStore {
            book = try! ProjectBook(inMemory: true, clock: { LaunchOptions.now })
            if !LaunchOptions.startsEmpty { book.seedDemoProjects() }
        } else {
            do {
                book = try ProjectBook(url: storeURL())
            } catch {
                quitBecauseTheStoreCannotBeOpened(error)
            }
        }
        return book
    }

    /// Tracks the demo history's Time Entries as if at their times and adds its Days Off, Planned Entries and Project Summaries, for the
    /// isolated store of snapshot runs, so the Input Line suggests its Activities and the menu bar shows its running Time Entry.
    func seedHistory(_ history: DemoHistory) {
        let clock = self.clock
        defer { self.clock = clock }
        for period in history.daysOff {
            try? addDaysOff(from: period.lowerBound, to: period.upperBound, calendar: history.calendar)
        }
        for plan in history.plannedEntries {
            _ = try? createPlannedEntry(plan.description, project: plan.projectID.flatMap(project), start: plan.start, end: plan.end,
                                        calendar: history.calendar)
        }
        for entry in history.timeEntries.sorted(by: { $0.start < $1.start }) {
            guard let activity = history.activity(entry.activityID) else { continue }
            self.clock = { entry.start }
            _ = try? start(activity.description, project: activity.projectID.flatMap(project))
            guard let end = entry.end else { continue }
            self.clock = { end }
            try? stopTracking()
        }
        self.clock = clock
        for summary in history.projectSummaries { seedSummary(summary, calendar: history.calendar) }
    }

    private func seedSummary(_ summary: DemoProjectSummary, calendar: Calendar) {
        let project = summary.projectID.flatMap(project)
        func store() {
            if summary.isEdited {
                try? setProjectSummary(summary.bullets.joined(separator: "\n"), day: summary.day, project: project, calendar: calendar)
            } else {
                try? setGeneratedProjectSummary(summary.bullets, day: summary.day, project: project, calendar: calendar)
            }
        }
        guard summary.isOutdated,
              let entry = timeEntries.first(where: { $0.activity?.project == project && calendar.isDate($0.start, inSameDayAs: summary.day) }),
              let activity = entry.activity
        else { return store() }
        // Outdated: written while one of its Time Entries started later than it does now.
        let start = entry.start, description = activity.descriptionText
        try? update(entry, start: start.addingTimeInterval(60), end: nil, description: description, project: project)
        store()
        try? update(entry, start: start, end: nil, description: description, project: project)
    }

    /// `Library/Application Support/Timetrack/Timetrack.store` in the app's container (docs/adr/0013), backed up by Time Machine.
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
        if let error = error as? StoreMigrationError {
            alert.informativeText += "\n\n" + String(
                localized: "Your data from before the update is in this folder: \(error.copy.path(percentEncoded: false))",
                comment: "Added to the alert when the store of an earlier version cannot be migrated; the argument is a path")
        }
        alert.addButton(withTitle: String(localized: "Quit", comment: "Button that quits Timetrack"))
        alert.runModal()
        exit(1)
    }

    /// The isolated store's demo history refers to the demo Projects by their fixed ids (docs/adr/0006).
    private func seedDemoProjects() {
        for demo in DemoData.demoProjects {
            do {
                let project = try createProject(id: demo.id, name: demo.name, description: demo.description, colorHex: demo.colorHex)
                if demo.isArchived { try archive(project) }
            } catch {
                NSLog("Timetrack: cannot seed the demo Project \(demo.name): \(error)")
            }
        }
    }
}
