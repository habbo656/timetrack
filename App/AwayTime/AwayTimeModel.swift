import Foundation
import Observation
import TimetrackMockData

/// State of the Away Time dialog: where the Away Time goes and what tracks afterwards.
/// Resolution comes from the mock data (Phase 2: TimetrackCore).
@MainActor
@Observable
final class AwayTimeModel {
    enum Choice: String, CaseIterable {
        case lastActivity = "last", newActivity = "new", existingActivity = "existing", discard
    }

    let data: MockDataSet
    let awayTime: MockAwayTime
    private let resolve: (AwayTimeAssignment, _ thenTracking: Bool) -> Void

    var choice: Choice
    /// Input line syntax: description with optional `@Name`.
    var newActivityText: String
    var existingActivityID: MockActivity.ID?
    var keepsTracking = true

    init(data: MockDataSet, awayTime: MockAwayTime, choice: Choice = .lastActivity, newActivityText: String = "",
         resolve: @escaping (AwayTimeAssignment, Bool) -> Void) {
        self.data = data
        self.awayTime = awayTime
        self.choice = choice
        self.newActivityText = newActivityText
        self.resolve = resolve
        existingActivityID = existingActivities.first?.id
    }

    var lastActivity: MockActivity? { data.activity(awayTime.lastActivityID) }

    /// The previous Activities offered for "Existing Activity", most recently used first.
    var existingActivities: [MockActivity] { data.activitiesByRecentUse() }

    /// `nil` while the chosen option is incomplete (e.g. a new Activity with an unknown `@Project`).
    var assignment: AwayTimeAssignment? {
        switch choice {
        case .lastActivity: .lastActivity
        case .discard: .discard
        case .newActivity:
            if case let .success(.start(description, projectID)) = data.parseInputLine(newActivityText) {
                .activity(description: description, projectID: projectID)
            } else {
                nil
            }
        case .existingActivity:
            existingActivityID.flatMap(data.activity).map { .activity(description: $0.description, projectID: $0.projectID) }
        }
    }

    /// Notice under the new Activity field.
    var newActivityNotice: String? {
        guard choice == .newActivity else { return nil }
        switch data.parseInputLine(newActivityText) {
        case .success(.stop): return InputLineError.missingDescription.notice // `stop` is no Activity here
        case let .failure(error): return error.notice
        case .success(.start): return nil
        }
    }

    /// What "keep tracking" would track: the assigned Activity, or the last one on discard.
    var nextActivityDescription: String? {
        switch assignment {
        case .lastActivity?, .discard?: lastActivity?.description
        case let .activity(description, _)?: description
        case nil: nil
        }
    }

    func apply() {
        guard let assignment else { return }
        resolve(assignment, keepsTracking)
    }
}
