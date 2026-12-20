import Foundation
import TimetrackMockData

// Prototype-only presentation of the menu bar (spec #5, Phase 1); Phase 2 feeds it from TimetrackCore.

/// What the menu bar shows next to the icon. Mock setting; the real one lives in Settings (#13).
enum MenuBarDisplay: String, CaseIterable {
    case iconOnly = "icon", runningDuration = "duration", todayTotal = "total"

    static let defaultsKey = "prototype.menuBarDisplay"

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

    init(data: MockDataSet, now: Date) {
        let model = ReportPrototypeModel(data: data, openedAt: now)
        todayMinutes = model.dayGroup(for: now).trackedMinutes
        running = data.runningTimeEntry.flatMap { entry in
            guard let activity = data.activity(entry.activityID) else { return nil }
            return Running(
                activity: activity.description,
                project: data.project(activity.projectID),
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
        return "\(running.activity)\n\(Format.projectName(running.project)) · \(Format.duration(minutes: running.minutes))\n\(todayLine)"
    }

    /// Text next to the icon; empty for icon only, and for the running duration while idle.
    func buttonTitle(_ display: MenuBarDisplay) -> String {
        switch display {
        case .iconOnly: ""
        case .runningDuration: running.map { Format.duration(minutes: $0.minutes) } ?? ""
        case .todayTotal: Format.duration(minutes: todayMinutes)
        }
    }
}
