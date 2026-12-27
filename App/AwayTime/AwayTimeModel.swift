import Foundation
import Observation
import TimetrackCore
import TimetrackMockData

/// State of the Away Time dialog for TimetrackCore's pending Away Time: where it goes and what tracks afterwards.
@MainActor
@Observable
final class AwayTimeModel {
    enum Choice: String, CaseIterable {
        case lastActivity = "last", newActivity = "new", existingActivity = "existing", discard
    }

    @ObservationIgnored private let store: PrototypeStore
    /// Grows when the user leaves again before answering.
    var awayTime: AwayTime
    private let resolve: (AwayTimeAssignment, _ thenTracking: Bool) -> Void

    var choice: Choice
    /// Input line syntax: description with optional `@Name`.
    var newActivityText: String
    let completion = ProjectCompletion()
    var existingActivityID: UUID?
    var keepsTracking = true

    init(store: PrototypeStore, awayTime: AwayTime, choice: Choice = .lastActivity, newActivityText: String = "",
         resolve: @escaping (AwayTimeAssignment, Bool) -> Void) {
        self.store = store
        self.awayTime = awayTime
        self.choice = choice
        self.newActivityText = newActivityText
        self.resolve = resolve
        existingActivityID = existingActivities.first?.id
    }

    /// The Projects, for colours and names; read live, as Projects can change while the dialog is open.
    var data: MockDataSet { store.data }

    var lastActivity: Activity { awayTime.lastActivity }

    /// The previous Activities offered for "Existing Activity", most recently used first; none of archived Projects.
    var existingActivities: [Activity] {
        store.projectBook.activitiesByRecentUse.filter { $0.project?.isArchived != true }
    }

    /// `nil` while the chosen option is incomplete (e.g. a new Activity with an unknown `@Project`).
    var assignment: AwayTimeAssignment? {
        switch choice {
        case .lastActivity: .lastActivity
        case .discard: .discard
        case .newActivity:
            if case let .success(.start(description, projectID)) = store.parseInputLine(newActivityText) {
                .activity(description: description, project: projectID.flatMap(store.projectBook.project))
            } else {
                nil
            }
        case .existingActivity:
            existingActivities.first { $0.id == existingActivityID }.map { .activity(description: $0.descriptionText, project: $0.project) }
        }
    }

    /// Notice under the new Activity field.
    var newActivityNotice: String? {
        guard choice == .newActivity, case let .failure(error) = store.parseInputLine(newActivityText) else { return nil }
        return completion.notice(for: error)
    }

    /// What "keep tracking" would track: the assigned Activity, or the last one on discard.
    var nextActivityDescription: String? {
        switch assignment {
        case .lastActivity?, .discard?: lastActivity.descriptionText
        case let .activity(description, _)?: description
        case nil: nil
        }
    }

    func apply() {
        guard let assignment else { return }
        resolve(assignment, keepsTracking)
    }
}
