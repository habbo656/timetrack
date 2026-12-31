import Foundation

/// What the widgets need to know, written by the app into a file, since the widget extension does not open the store
/// (docs/adr/0010). It changes only when the user's data or the Day does, not while time passes: `state(at:)` counts the
/// running Time Entry, the rounding and a new Day on from it.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public struct Project: Codable, Equatable, Sendable {
        public let id: UUID
        public let name: String
        public let colorHex: String

        public init(id: UUID, name: String, colorHex: String) {
            self.id = id
            self.name = name
            self.colorHex = colorHex
        }
    }

    public struct Running: Codable, Equatable, Sendable {
        public let activity: String
        /// `nil`: No Project.
        public let project: Project?
        public let start: Date

        public init(activity: String, project: Project?, start: Date) {
            self.activity = activity
            self.project = project
            self.start = start
        }
    }

    public struct ProjectTime: Codable, Equatable, Sendable {
        /// `nil`: No Project.
        public let project: Project?
        public var minutes: Int

        public init(project: Project?, minutes: Int) {
            self.project = project
            self.minutes = minutes
        }
    }

    struct Target: Codable, Equatable {
        let day: Date
        let minutes: Int
        let isDayOff: Bool
    }

    /// The app is considered gone (quit, crashed) when it has not written for this long; it writes every minute.
    static let staleAfter: TimeInterval = 5 * 60
    /// How far the widgets plan ahead while tracking, and so how long one may go on counting after a crash.
    static let plannedMinutes = 60
    static let plannedDays = 7

    public var writtenAt: Date
    /// The start of the Day `finished` belongs to.
    let day: Date
    var running: Running?
    /// Unrounded, without the running Time Entry.
    var finished: [ProjectTime]
    let roundingGridMinutes: Int
    /// From `day` on.
    let targets: [Target]

    /// Whether the app can have written it: with a rounding grid it offers, times that fit into a Day (25 hours when the
    /// clocks change) and dates the calendar can calculate with.
    public var isPlausible: Bool {
        let dates = [writtenAt, day] + targets.map(\.day) + (running.map { [$0.start] } ?? [])
        return ProjectBook.roundingGrids.contains(roundingGridMinutes)
            && finished.allSatisfy { (0...25 * 60).contains($0.minutes) }
            && targets.allSatisfy { (0...24 * 60).contains($0.minutes) }
            && dates.allSatisfy { (Date.distantPast...Date.distantFuture).contains($0) }
    }

    /// Whether both show the same, whenever they were written.
    public func hasSameContent(as other: WidgetSnapshot) -> Bool {
        var other = other
        other.writtenAt = writtenAt
        return self == other
    }

    /// With the running Time Entry ended at `moment`, for the app to write when it quits.
    public func stopped(at moment: Date, calendar: Calendar) -> WidgetSnapshot {
        var result = self
        result.running = nil
        result.finished = times(at: moment, dayStart: day, calendar: calendar)
        return result
    }

    /// The snapshot to show at `now`: when the app is gone without having ended the running Time Entry, tracking counts
    /// as stopped when it last wrote.
    public func current(at now: Date, calendar: Calendar) -> WidgetSnapshot {
        now.timeIntervalSince(writtenAt) > Self.staleAfter ? stopped(at: writtenAt, calendar: calendar) : self
    }

    public func state(at moment: Date, calendar: Calendar) -> WidgetState {
        let dayStart = calendar.startOfDay(for: moment)
        let target = targets.first { $0.day == dayStart }
        let times = times(at: moment, dayStart: dayStart, calendar: calendar)
            .map { ProjectTime(project: $0.project, minutes: ProjectBook.rounded($0.minutes, toGrid: roundingGridMinutes)) }
            .filter { $0.minutes > 0 }
            .sorted { lhs, rhs in
                guard lhs.minutes == rhs.minutes else { return lhs.minutes > rhs.minutes }
                guard let left = lhs.project, let right = rhs.project else { return lhs.project != nil && rhs.project == nil }
                return left.name.localizedStandardCompare(right.name) == .orderedAscending
            }
        return WidgetState(running: running, projects: times, targetMinutes: target?.minutes ?? 0, isDayOff: target?.isDayOff ?? false)
    }

    /// When the widgets change by themselves from `now` on: every minute while tracking, otherwise with each new Day.
    public func changes(from now: Date, calendar: Calendar) -> [Date] {
        guard running != nil else {
            return [now] + sequence(first: calendar.nextDay(after: calendar.startOfDay(for: now))) { calendar.nextDay(after: $0) }
                .prefix(Self.plannedDays)
        }
        let minute = (now.timeIntervalSinceReferenceDate / 60).rounded(.down)
        return [now] + (1...Self.plannedMinutes).map { Date(timeIntervalSinceReferenceDate: (minute + Double($0)) * 60) }
    }

    /// Unrounded times on the Day starting at `dayStart`, the running Time Entry counted up to `moment`.
    private func times(at moment: Date, dayStart: Date, calendar: Calendar) -> [ProjectTime] {
        var times = dayStart == day ? finished : []
        guard let running else { return times }
        let end = min(moment, calendar.nextDay(after: dayStart))
        // Only full minutes, like the Report: it rounds, but counts up to `ProjectBook.currentMinute`, while `moment` has seconds.
        let minutes = Int(end.timeIntervalSince(max(running.start, dayStart)) / 60)
        guard minutes > 0 else { return times }
        if let index = times.firstIndex(where: { $0.project?.id == running.project?.id }) {
            times[index].minutes += minutes
        } else {
            times.append(ProjectTime(project: running.project, minutes: minutes))
        }
        return times
    }
}

/// What the widgets show at one moment.
public struct WidgetState: Equatable, Sendable {
    /// `nil` when not tracking.
    public let running: WidgetSnapshot.Running?
    /// Today's Projects, rounded as in the Report, longest first; without those rounded to nothing.
    public let projects: [WidgetSnapshot.ProjectTime]
    /// 0 on a Day Off and on Days without Target Hours.
    public let targetMinutes: Int
    public let isDayOff: Bool

    public init(running: WidgetSnapshot.Running?, projects: [WidgetSnapshot.ProjectTime], targetMinutes: Int, isDayOff: Bool) {
        self.running = running
        self.projects = projects
        self.targetMinutes = targetMinutes
        self.isDayOff = isDayOff
    }

    public var trackedMinutes: Int { projects.reduce(0) { $0 + $1.minutes } }
    public var differenceMinutes: Int { trackedMinutes - targetMinutes }
}

extension ProjectBook {
    /// Today's times, the running Time Entry and the Target Hours of the next Days, for the widgets.
    public func widgetSnapshot(calendar: Calendar, roundingGridMinutes: Int) -> WidgetSnapshot {
        func value(_ project: Project?) -> WidgetSnapshot.Project? {
            project.map { WidgetSnapshot.Project(id: $0.id, name: $0.name, colorHex: $0.colorHex) }
        }
        let now = clock()
        let today = calendar.startOfDay(for: now)
        let finished = report(days: [today], calendar: calendar, roundingGridMinutes: 1, runningUntil: currentMinute)[0].projects
            .compactMap { project -> WidgetSnapshot.ProjectTime? in
                let minutes = project.activities.flatMap(\.segments).filter { $0.timeEntry.end != nil }.reduce(0) { $0 + $1.minutes }
                return minutes > 0 ? WidgetSnapshot.ProjectTime(project: value(project.project), minutes: minutes) : nil
            }
        let targetHours = targetHours(calendar: calendar)
        let days = sequence(first: today) { calendar.nextDay(after: $0) }.prefix(WidgetSnapshot.plannedDays + 1)
        return WidgetSnapshot(
            writtenAt: now, day: today,
            running: runningTimeEntry.flatMap { entry in
                entry.activity.map { .init(activity: $0.descriptionText, project: value($0.project), start: entry.start) }
            },
            finished: finished, roundingGridMinutes: roundingGridMinutes,
            targets: days.map { .init(day: $0, minutes: targetHours.minutes(on: $0), isDayOff: targetHours.isDayOff($0)) })
    }
}
