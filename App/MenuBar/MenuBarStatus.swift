import Foundation
import TimetrackCore

extension AppSettings.MenuBarDisplay {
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
        let project: ProjectValue?
        let minutes: Int
        /// Until then nothing stops it by itself.
        let bookedUntil: Date?
    }

    /// `nil` when not tracking.
    let running: Running?
    /// Today's tracked time, rounded per Project like the Report's Day total.
    let todayMinutes: Int
    /// The times "Book Until" offers.
    let bookingTimes: [Date]

    /// Real tracking from the core; `projects` gives the Project's presentation.
    @MainActor
    init(book: ProjectBook, projects: [ProjectValue], now: Date, roundingGridMinutes: Int) {
        todayMinutes = book.trackedMinutes(onDayOf: now, calendar: .timetrack, roundingGridMinutes: roundingGridMinutes)
        bookingTimes = book.bookingTimes(calendar: .timetrack)
        running = book.runningTimeEntry.flatMap { entry in
            guard let activity = entry.activity else { return nil }
            return Running(
                activity: activity.descriptionText,
                project: activity.project.flatMap { project in projects.first { $0.id == project.id } },
                minutes: max(Int(now.timeIntervalSince(entry.start) / 60), 0),
                bookedUntil: book.bookedUntil)
        }
    }

    var isTracking: Bool { running != nil }

    var symbolName: String { isTracking ? "record.circle.fill" : "pause.circle" }

    var todayLine: String {
        String(localized: "Today: \(Format.duration(minutes: todayMinutes))", comment: "Today's total in menu and tooltip")
    }

    /// "booked until 16:00"; `nil` without a booking.
    var bookingLine: String? {
        running?.bookedUntil.map {
            String(localized: "booked until \(Format.time($0))", comment: "The running Time Entry's booking, in menu and tooltip")
        }
    }

    /// Activity, Project, running duration, booking and today's total; "Not tracking" plus today's total when idle.
    var tooltip: String {
        guard let running else {
            return "\(String(localized: "Not tracking"))\n\(todayLine)"
        }
        let project = "\(Format.projectName(running.project)) (\(Format.duration(minutes: running.minutes)))"
        return [running.activity, project, bookingLine, todayLine].compactMap(\.self).joined(separator: "\n")
    }

    /// Text next to the icon; empty for icon only, and for the running duration while idle.
    func buttonTitle(_ display: AppSettings.MenuBarDisplay) -> String {
        switch display {
        case .iconOnly: ""
        case .runningDuration: running.map { Format.duration(minutes: $0.minutes) } ?? ""
        case .todayTotal: Format.duration(minutes: todayMinutes)
        }
    }
}
