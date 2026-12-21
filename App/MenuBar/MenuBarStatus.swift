import Foundation
import TimetrackCore
import TimetrackMockData

extension MockSettings.MenuBarDisplay {
    var title: String {
        switch self {
        case .iconOnly: String(localized: "Icon Only", comment: "Menu bar display setting")
        case .runningDuration: String(localized: "Running Duration", comment: "Menu bar display setting")
        case .todayTotal: String(localized: "Today's Total", comment: "Menu bar display setting")
        }
    }
}

/// The menu bar's state at one moment: the running Time Entry (if any) and today's total.
struct MenuBarStatus {
    struct Running {
        let activity: String
        let project: MockProject?
        let minutes: Int
    }

    /// `nil` when not tracking.
    let running: Running?
    /// Today's tracked time, rounded per Project like the Report's Day total.
    let todayMinutes: Int

    /// Real tracking from the core; `projects` gives the Project's presentation.
    @MainActor
    init(book: ProjectBook, projects: [MockProject], now: Date, roundingGridMinutes: Int) {
        todayMinutes = book.trackedMinutes(onDayOf: now, calendar: MockData.calendar, roundingGridMinutes: roundingGridMinutes)
        running = book.runningTimeEntry.flatMap { entry in
            guard let activity = entry.activity else { return nil }
            return Running(
                activity: activity.descriptionText,
                project: activity.project.flatMap { project in projects.first { $0.id == project.id } },
                minutes: max(Int(now.timeIntervalSince(entry.start) / 60), 0))
        }
    }

    var isTracking: Bool { running != nil }

    var symbolName: String { isTracking ? "record.circle.fill" : "pause.circle" }

    var todayLine: String {
        String(localized: "Today: \(Format.duration(minutes: todayMinutes))", comment: "Today's total in menu and tooltip")
    }

    /// Activity, Project, running duration and today's total; "Not tracking" plus today's total when idle.
    var tooltip: String {
        guard let running else {
            return "\(String(localized: "Not tracking"))\n\(todayLine)"
        }
        return "\(running.activity)\n\(Format.projectName(running.project)) (\(Format.duration(minutes: running.minutes)))\n\(todayLine)"
    }

    /// Text next to the icon; empty for icon only, and for the running duration while idle.
    func buttonTitle(_ display: MockSettings.MenuBarDisplay) -> String {
        switch display {
        case .iconOnly: ""
        case .runningDuration: running.map { Format.duration(minutes: $0.minutes) } ?? ""
        case .todayTotal: Format.duration(minutes: todayMinutes)
        }
    }
}
