import Foundation
import TimetrackMockData

/// What the "Now" widget shows. Prototype (#82): filled with mock data only.
struct NowWidgetContent {
    struct Running {
        let activity: String
        /// `nil`: No Project.
        let project: MockProject?
        let start: Date
    }

    /// `nil` when not tracking.
    let running: Running?
    /// Today's tracked time, rounded as in the Report.
    let todayMinutes: Int
}

/// What the "Today" widget shows. Prototype (#82): filled with mock data only.
struct TodayWidgetContent {
    struct ProjectTime {
        /// `nil`: No Project.
        let project: MockProject?
        /// Rounded as in the Report.
        let minutes: Int
    }

    /// Longest first.
    let projects: [ProjectTime]
    /// 0 on a Day Off and on Days without Target Hours.
    let targetMinutes: Int
    let isDayOff: Bool

    var trackedMinutes: Int { projects.reduce(0) { $0 + $1.minutes } }
    var differenceMinutes: Int { trackedMinutes - targetMinutes }
}

extension NowWidgetContent {
    /// The running Activity started 84 minutes before `now`.
    static func tracking(now: Date) -> Self {
        Self(running: Running(activity: "Fix login redirect", project: MockData.demoProjects[0], start: now.addingTimeInterval(-84 * 60)),
             todayMinutes: 315)
    }

    static func longText(now: Date) -> Self {
        Self(running: Running(activity: "Prepare the quarterly planning workshop with the design and support teams", project: nil,
                              start: now.addingTimeInterval(-605 * 60)),
             todayMinutes: 605)
    }

    static let idle = Self(running: nil, todayMinutes: 315)
}

extension TodayWidgetContent {
    private static func times(_ minutes: [Int]) -> [ProjectTime] {
        zip(MockData.demoProjects.map(Optional.some) + [nil], minutes).map { ProjectTime(project: $0, minutes: $1) }
    }

    static let partial = Self(projects: times([165, 90, 60]), targetMinutes: 480, isDayOff: false)
    static let overtime = Self(projects: times([240, 120, 75, 45, 30]), targetMinutes: 480, isDayOff: false)
    static let empty = Self(projects: [], targetMinutes: 480, isDayOff: false)
    static let dayOff = Self(projects: times([45]), targetMinutes: 0, isDayOff: true)
}
