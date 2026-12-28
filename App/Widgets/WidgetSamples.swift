import Foundation
import TimetrackCore
import TimetrackDemoData

extension ProjectValue {
    /// The widget's Project in the UI's terms.
    init(_ project: WidgetSnapshot.Project) {
        self.init(id: project.id, name: project.name, description: nil, colorHex: project.colorHex, isArchived: false)
    }
}

/// Demo content for the widget gallery and the `widgets` snapshot.
extension WidgetState {
    /// Nothing known: the app has not run yet.
    static let empty = WidgetState(running: nil, projects: [], targetMinutes: 0, isDayOff: false)

    private static let projects = DemoData.demoProjects.map { WidgetSnapshot.Project(id: $0.id, name: $0.name, colorHex: $0.colorHex) }

    private static func sample(_ minutes: [Int], running: WidgetSnapshot.Running? = nil, target: Int = 480, isDayOff: Bool = false) -> WidgetState {
        WidgetState(running: running,
                    projects: zip(projects.map(Optional.some) + [nil], minutes).map { WidgetSnapshot.ProjectTime(project: $0, minutes: $1) },
                    targetMinutes: target, isDayOff: isDayOff)
    }

    /// Running for 84 minutes.
    static func tracking(now: Date) -> WidgetState {
        sample([165, 90, 60], running: .init(activity: "Fix login redirect", project: projects[0], start: now.addingTimeInterval(-84 * 60)))
    }

    static func longText(now: Date) -> WidgetState {
        sample([], running: .init(activity: "Prepare the quarterly planning workshop with the design and support teams", project: nil,
                                  start: now.addingTimeInterval(-605 * 60)))
    }

    static let idle = sample([165, 90, 60])
    static let overtime = sample([240, 120, 75, 45, 30])
    static let untracked = sample([])
    static let dayOff = sample([45], target: 0, isDayOff: true)
}
