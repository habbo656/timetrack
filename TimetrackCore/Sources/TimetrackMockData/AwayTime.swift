import Foundation

// Away Time on mock data, for the Phase 1 prototype (ticket #9).
// Phase 2 replaces it with TimetrackCore's system events and "resolve Away Time" command.

/// The interval between tracking stopping automatically and the user's return.
public struct MockAwayTime: Equatable, Sendable {
    public let start: Date
    public let end: Date
    /// The Activity that was running when tracking stopped.
    public let lastActivityID: MockActivity.ID

    public var minutes: Int { Int(end.timeIntervalSince(start) / 60) }

    public init(start: Date, end: Date, lastActivityID: MockActivity.ID) {
        self.start = start
        self.end = end
        self.lastActivityID = lastActivityID
    }
}

/// Where the user puts the Away Time.
public enum MockAwayTimeAssignment: Equatable, Sendable {
    case lastActivity
    /// A new or a chosen existing Activity; an existing description and Project combination is reused.
    case activity(description: String, projectID: MockProject.ID?)
    /// The Away Time stays untracked; tracking on resumes the last Activity at the return.
    case discard
}

extension MockDataSet {
    /// Simulates tracking stopping automatically at `start` and the user returning at `end`:
    /// the running Time Entry ends at `start`. `nil` while nothing runs.
    public func simulatingAwayTime(from start: Date, returningAt end: Date) -> (data: MockDataSet, awayTime: MockAwayTime)? {
        guard let running = runningTimeEntry else { return nil }
        let away = MockAwayTime(start: start, end: end, lastActivityID: running.activityID)
        return (stoppingTracking(at: start), away)
    }

    /// Resolves `awayTime` by assigning it, then either keeps tracking the assigned Activity or stops.
    public func resolvingAwayTime(_ awayTime: MockAwayTime, assigningTo assignment: MockAwayTimeAssignment, thenTracking: Bool) -> MockDataSet {
        var copy = self
        var assignment = assignment
        if case let .activity(description, projectID) = assignment,
           let last = activity(awayTime.lastActivityID), last.description == description, last.projectID == projectID {
            assignment = .lastActivity
        }
        switch assignment {
        case .lastActivity:
            if let index = copy.timeEntries.firstIndex(where: { $0.activityID == awayTime.lastActivityID && $0.end == awayTime.start }) {
                copy.timeEntries[index].end = thenTracking ? nil : awayTime.end
            }
        case let .activity(description, projectID):
            copy = copy.startingActivity(description: description, projectID: projectID, at: awayTime.start)
            if !thenTracking { copy = copy.stoppingTracking(at: awayTime.end) }
        case .discard:
            if thenTracking, let last = activity(awayTime.lastActivityID) {
                copy = copy.startingActivity(description: last.description, projectID: last.projectID, at: awayTime.end)
            }
        }
        return copy
    }
}
