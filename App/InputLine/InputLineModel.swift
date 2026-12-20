import Foundation
import Observation
import TimetrackMockData

/// State of one opening of the input line: the typed text, the suggestion rows and the selected row.
/// Parsing, suggestions and completion come from the mock data (Phase 2: TimetrackCore).
@MainActor
@Observable
final class InputLineModel {
    enum Row: Identifiable {
        case activity(MockActivity, MockProject?)
        case project(MockProject)

        var id: UUID {
            switch self {
            case let .activity(activity, _): activity.id
            case let .project(project): project.id
            }
        }
    }

    /// The data as it was when the input line opened.
    let data: MockDataSet
    private let submit: (InputLineCommand) -> Void
    private let close: () -> Void

    var text: String {
        didSet {
            guard text != oldValue else { return }
            submitError = nil
            // A completion list pre-selects its first entry, so Enter or Tab completes right away;
            // Activity suggestions are only selected with the arrow keys.
            selection = isCompleting ? 0 : nil
        }
    }

    /// Index into `rows`; `nil` submits the typed text on Enter.
    var selection: Int?
    /// Set when Enter was refused; cleared on the next edit.
    private var submitError: InputLineError?

    init(data: MockDataSet, text: String = "", submit: @escaping (InputLineCommand) -> Void, close: @escaping () -> Void) {
        self.data = data
        self.text = text
        self.submit = submit
        self.close = close
        selection = isCompleting ? 0 : nil
    }

    var isCompleting: Bool { !data.projectCompletions(for: text).isEmpty }

    /// Project completions while an `@` word is being typed, otherwise up to 8 Activity suggestions.
    var rows: [Row] {
        let completions = data.projectCompletions(for: text)
        if !completions.isEmpty { return completions.map(Row.project) }
        return data.activitySuggestions(for: text).map { .activity($0, data.project($0.projectID)) }
    }

    var isTracking: Bool { data.runningTimeEntry != nil }

    /// The running Activity as it would be typed, e.g. "Checkout API @Acme"; a prompt when idle.
    var placeholder: String {
        guard let entry = data.runningTimeEntry, let activity = data.activity(entry.activityID) else {
            return String(localized: "What are you working on?", comment: "Input line placeholder when not tracking")
        }
        return [activity.description, data.project(activity.projectID).map { "@\($0.name)" }]
            .compactMap { $0 }
            .joined(separator: " ")
    }

    /// Inline notice: an unknown `@Name` as soon as it is typed, a missing description after Enter.
    var notice: String? {
        if case let .failure(.unknownProject(name)) = data.parseInputLine(text), !isCompleting {
            return String(localized: "No Project named “@\(name)”.", comment: "Input line notice for an unknown @Project")
        }
        if case .failure(.multipleProjects) = data.parseInputLine(text) {
            return String(localized: "Use only one @Project.", comment: "Input line notice for several @Projects")
        }
        if submitError == .missingDescription {
            return String(localized: "Type a description for the Activity.", comment: "Input line notice when only @Project was typed")
        }
        return nil
    }

    // MARK: Keyboard

    func moveSelection(by offset: Int) {
        let count = rows.count
        guard count > 0 else { return }
        switch selection {
        case nil: selection = offset > 0 ? 0 : nil
        case let index?:
            let next = index + offset
            selection = next < 0 ? nil : min(next, count - 1)
        }
    }

    /// Enter: completes or starts the selected row, otherwise submits the typed text.
    func confirm() {
        if let selection, rows.indices.contains(selection) {
            choose(rows[selection])
            return
        }
        switch data.parseInputLine(text) {
        case let .success(command): submit(command)
        case .failure(.empty): break
        case let .failure(error): submitError = error
        }
    }

    /// Tab: completes the selected (or first) Project while an `@` word is being typed.
    func complete() {
        guard isCompleting, case let .project(project) = rows[selection ?? 0] else { return }
        choose(.project(project))
    }

    func choose(_ row: Row) {
        switch row {
        case let .project(project): text = data.completingProject(project, in: text)
        case let .activity(activity, _): submit(.start(description: activity.description, projectID: activity.projectID))
        }
    }

    func cancel() {
        close()
    }
}
