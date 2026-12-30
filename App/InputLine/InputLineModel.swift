import Foundation
import Observation
import TimetrackCore

/// What a submitted Input Line asks for.
enum InputLineCommand: Equatable {
    /// Start tracking the Activity with this description and Project (`nil`: No Project).
    case start(description: String, projectID: ProjectValue.ID?)
    case stop
}

/// State of one opening of the input line: the typed text, the suggestion rows and the selected row.
/// Parsing, suggestions and the running Activity come from TimetrackCore; `@` completion from the
/// Projects in `data`, which mirror the real ones.
@MainActor
@Observable
final class InputLineModel {
    enum Row: Identifiable {
        case activity(Suggestion)
        case project(ProjectValue)
        /// The Activity a meeting interrupted: the meeting was part of it.
        case interrupted(Suggestion)
        /// An event at the time of the meeting; choosing it fills in its title, so that a Project can be added.
        case event(MeetingEvent)

        /// The interrupted Activity may be suggested as well.
        var id: String {
            switch self {
            case let .activity(suggestion): suggestion.id.uuidString
            case let .project(project): project.id.uuidString
            case .interrupted: "interrupted"
            case let .event(event): "event " + event.event.id
            }
        }

        /// What VoiceOver reads.
        var spokenText: String {
            switch self {
            case let .activity(suggestion): "\(suggestion.description), \(Format.projectName(suggestion.project))"
            case let .project(project): ["@\(project.name)", project.description].compactMap { $0 }.joined(separator: ", ")
            case let .interrupted(suggestion): "\(Self.partOf(suggestion)), \(Format.projectName(suggestion.project))"
            case let .event(event):
                [String(localized: "Calendar event: \(event.title)", comment: "Tooltip of a calendar event in the Timeline"), event.timeRange,
                 event.project.map { Format.projectName($0) }].compactMap(\.self).joined(separator: ", ")
            }
        }

        /// The interrupted Activity's row.
        static func partOf(_ suggestion: Suggestion) -> String {
            String(localized: "Part of “\(suggestion.description)”", comment: "Answer about a meeting: it belongs to the Activity it interrupted")
        }
    }

    /// A previous Activity offered while typing.
    struct Suggestion: Identifiable {
        let id: UUID
        let description: String
        let project: ProjectValue?
    }

    /// The running Activity, shown as the placeholder.
    struct Running {
        let activity: String
        let project: ProjectValue?
    }

    /// The data as it was when the input line opened.
    let data: ProjectDirectory
    /// The running Activity as it was when the input line opened; `nil` while idle.
    let running: Running?
    /// Set when the line asks about a meeting instead of starting an Activity.
    let question: MeetingQuestion?
    /// The events at the time of the meeting.
    let events: [MeetingEvent]
    /// The one last filled in.
    private var filledInEvent: MeetingEvent?
    /// The text the line opened with.
    private let initialText: String
    /// Which of the questions asked in a row this is, and how many there are by now.
    var questionPosition = (position: 1, count: 1)
    private let parse: (String) -> Result<InputLineCommand, InputLineRejection>
    private let suggest: (String) -> [Suggestion]
    private let submit: (InputLineCommand) -> Void
    private let assign: (ActivityValue.ID) -> Void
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
    private var submitError: InputLineRejection?

    /// A single, likely one of the `events` is filled in instead of the bare prefix `text`.
    init(data: ProjectDirectory, running: Running?, question: MeetingQuestion? = nil, events: [MeetingEvent] = [], text: String = "",
         parse: @escaping (String) -> Result<InputLineCommand, InputLineRejection>,
         suggest: @escaping (String) -> [Suggestion], submit: @escaping (InputLineCommand) -> Void,
         assign: @escaping (ActivityValue.ID) -> Void = { _ in }, close: @escaping () -> Void) {
        self.data = data
        self.running = running
        self.question = question
        self.parse = parse
        self.suggest = suggest
        self.events = events
        let only = events.count == 1 && events[0].isLikely && text == MeetingQuestion.prefix ? events[0] : nil
        filledInEvent = only
        initialText = only?.text ?? text
        self.text = initialText
        self.submit = submit
        self.assign = assign
        self.close = close
        selection = isCompleting ? 0 : nil
    }

    var isCompleting: Bool { !data.projectCompletions(for: text).isEmpty }

    /// Project completions while an `@` word is being typed, otherwise up to 8 Activity suggestions. The events at the time of a
    /// meeting and the Activity it interrupted come first, and last once the user types something else.
    var rows: [Row] {
        let completions = data.projectCompletions(for: text)
        if !completions.isEmpty { return completions.map(Row.project) }
        let activities = suggest(text).map(Row.activity)
        let answers = events.filter { $0.text != text }.map(Row.event) + (question?.interrupted.map {
            [Row.interrupted(.init(id: $0.id, description: $0.description, project: data.project($0.projectID)))]
        } ?? [])
        let isUntouched = text.isEmpty || text == MeetingQuestion.prefix || text == initialText || text == filledInEvent?.text
        return isUntouched ? answers + activities : activities + answers
    }

    /// The event that a meeting named like this was: one with just this title, or the one filled in, whose title may have
    /// been continued.
    func event(named description: String) -> CalendarEvent? {
        if let filledInEvent, description == filledInEvent.title { return filledInEvent.event }
        if let event = events.first(where: { $0.title == description }) { return event.event }
        return filledInEvent.flatMap { description.hasPrefix($0.title + " ") ? $0.event : nil }
    }

    var isTracking: Bool { running != nil }

    /// The running Activity as it would be typed, e.g. "Checkout API @Acme"; a prompt when idle.
    var placeholder: String {
        if question != nil { return String(localized: "Description @Project") }
        guard let running else {
            return String(localized: "What are you working on?", comment: "Input line placeholder when not tracking")
        }
        return [running.activity, running.project.map { "@\($0.name)" }].compactMap { $0 }.joined(separator: " ")
    }

    /// Inline notice: an unknown `@Name` as soon as it is typed, a missing description after Enter.
    var notice: String? {
        switch parse(text) {
        case .failure(.unknownProject) where isCompleting: nil
        case let .failure(error) where error != .missingDescription: error.notice
        default: submitError?.notice
        }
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
        switch parse(text) {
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
        case let .activity(suggestion): submit(.start(description: suggestion.description, projectID: suggestion.project?.id))
        case let .interrupted(suggestion): assign(suggestion.id)
        case let .event(event):
            filledInEvent = event
            text = event.text
        }
    }

    func cancel() {
        close()
    }
}
