import Foundation
import Observation

/// Whether the language model can write Project Summaries.
public enum SummaryAvailability: Equatable, Sendable {
    public enum UnavailableReason: Equatable, Sendable {
        case appleIntelligenceOff, deviceNotEligible
    }

    case available
    /// Still being downloaded or prepared by the system.
    case preparing
    case unavailable(UnavailableReason)
}

/// What the language model is asked for one Project Summary.
public struct SummaryRequest: Equatable, Sendable {
    /// The Summary Prompt and the language.
    public let instructions: String
    /// The Project's Activities with their durations, longest first.
    public let prompt: String

    public init(instructions: String, prompt: String) {
        self.instructions = instructions
        self.prompt = prompt
    }
}

/// The language model (Seam B of spec #5): implemented with `FoundationModels` in the app and faked in tests.
@MainActor
public protocol SummaryGenerator {
    var availability: SummaryAvailability { get }
    /// Returns once `availability` is no longer `preparing`; throws when its task is cancelled.
    func waitWhilePreparing() async throws
    func bullets(for request: SummaryRequest) async throws -> [String]
}

/// Generates Project Summaries one after the other and stores them (spec #5, stories 65 to 76). One run at a time; a
/// request during a run is ignored.
@MainActor
@Observable
public final class Summarizer {
    public enum Phase: Equatable, Sendable {
        case idle
        /// Waiting for the language model; generation starts by itself.
        case preparing
        /// `done` of `total` Project Summaries are finished.
        case generating(done: Int, total: Int)
    }

    /// What the user should know about the last run.
    public enum Notice: Equatable, Sendable {
        /// Plain Lists were stored instead.
        case unavailable(SummaryAvailability.UnavailableReason)
        /// So many Project Summaries could not be generated and stay as they were.
        case failed(count: Int)
    }

    public private(set) var phase = Phase.idle
    public private(set) var notice: Notice?
    /// Told after each stored Project Summary.
    @ObservationIgnored public var onChange: (() -> Void)?

    @ObservationIgnored private let book: ProjectBook
    @ObservationIgnored private let generator: any SummaryGenerator
    @ObservationIgnored private var preparation: Task<Void, any Error>?
    /// Whether the user cancelled this run's wait for the language model.
    @ObservationIgnored private var isWaitCancelled = false

    /// One Project (`nil`: No Project) on one Day.
    private struct Target {
        let day: Date
        let projectID: UUID?
    }

    public init(book: ProjectBook, generator: any SummaryGenerator) {
        self.book = book
        self.generator = generator
    }

    /// Turns the language model on or off for all Project Summaries; existing ones stay as they are. Turned off, a run that
    /// waits for the model goes on without it at once, while one that generates finishes with it.
    public func setSummarizesWithModel(_ usesModel: Bool) throws {
        try book.setSummarizesWithModel(usesModel)
        if !usesModel { preparation?.cancel() }
    }

    /// Fills every missing or outdated Project Summary of these Days that was not edited by hand. A Plain List counts as
    /// missing once the language model is available.
    public func summarize(days: [Date], calendar: Calendar) async {
        await run(calendar: calendar) { [book] usesModel in
            book.report(days: days, calendar: calendar, roundingGridMinutes: 1, runningUntil: book.currentMinute).flatMap { day in
                day.projects.filter { project in
                    guard let summary = project.summary else { return true }
                    return !summary.isEdited && (summary.isOutdated || summary.isPlainList && usesModel)
                }
                .map { Target(day: day.day, projectID: $0.project?.id) }
            }
        }
    }

    /// Creates this one Project Summary or replaces it, even when it was edited by hand; without the language model by the
    /// Plain List.
    public func regenerate(day: Date, projectID: UUID?, calendar: Calendar) async {
        func current() -> ReportProject? { book.summaryGroup(day: day, projectID: projectID, calendar: calendar) }
        // As it is now: an edit made while the run waits or generates is a newer one and stays.
        let replaced = current()?.summary
        await run(calendar: calendar, isSingle: true, replacing: replaced) { _ in
            guard let group = current(), !Self.isProtected(group.summary, replacing: replaced) else { return [] }
            return [Target(day: day, projectID: projectID)]
        }
    }

    /// Stops waiting for the language model: "Summarize" stores the Plain Lists, a single Project Summary stays as it is
    /// or missing.
    public func cancelPreparing() {
        isWaitCancelled = true
        preparation?.cancel()
    }

    /// `targets` is asked again after waiting, since the history may have changed; its argument tells whether the
    /// language model writes the summaries. `isSingle`: for one Project Summary instead of "Summarize"; `replaced` is its
    /// present text, if any.
    private func run(calendar: Calendar, isSingle: Bool = false, replacing replaced: ProjectSummary? = nil,
                     targets: (_ usesModel: Bool) -> [Target]) async {
        guard phase == .idle else { return }
        defer { phase = .idle }
        notice = nil
        isWaitCancelled = false

        if book.summarizesWithModel, generator.availability == .preparing, !targets(true).isEmpty {
            phase = .preparing
            let preparation = Task { [generator] in try await generator.waitWhilePreparing() }
            self.preparation = preparation
            try? await preparation.value
            self.preparation = nil
        }
        // Still preparing: the user cancelled or turned the model off.
        let usesModel = book.summarizesWithModel && generator.availability == .available
        if isWaitCancelled, isSingle { return }
        let targets = targets(usesModel)
        // Turned off, the user knows why.
        if book.summarizesWithModel, case let .unavailable(reason) = generator.availability, !targets.isEmpty { notice = .unavailable(reason) }
        var failures = 0
        for (index, target) in targets.enumerated() {
            phase = .generating(done: index, total: targets.count)
            do {
                try await write(target, usesModel: usesModel, replacing: replaced, calendar: calendar)
            } catch {
                NSLog("Timetrack: cannot generate a Project Summary: \(error)")
                failures += 1
            }
        }
        if failures > 0 { notice = .failed(count: failures) }
    }

    /// Written by hand, unless it is the one to replace.
    private static func isProtected(_ summary: ProjectSummary?, replacing replaced: ProjectSummary?) -> Bool {
        summary?.isEdited == true && summary?.bullets != replaced?.bullets
    }

    private struct EmptyAnswer: Error {}

    private func write(_ target: Target, usesModel: Bool, replacing replaced: ProjectSummary?, calendar: Calendar) async throws {
        func group() -> ReportProject? {
            book.summaryGroup(day: target.day, projectID: target.projectID, calendar: calendar)
        }
        guard let before = group(), !Self.isProtected(before.summary, replacing: replaced) else { return }
        let source = ProjectBook.summarySource(before.activities)
        var bullets = before.activities.map(\.activity.descriptionText)
        if usesModel {
            let answer = ProjectBook.bullets(in: try await generator.bullets(for: request(for: before.activities)))
            // The model sometimes adds bullet points for work that was not done; the Activities come first.
            bullets = Array(answer.prefix(before.activities.count))
            if bullets.isEmpty { throw EmptyAnswer() }
            // Meanwhile the user may have deleted the time or written a summary by hand, which wins.
            guard let now = group(), !Self.isProtected(now.summary, replacing: replaced) else { return }
        }
        try book.storeSummary(bullets, day: target.day, projectID: target.projectID, isPlainList: !usesModel,
                              source: source, calendar: calendar)
        onChange?()
    }

    private func request(for activities: [ReportActivity]) -> SummaryRequest {
        let language = switch book.summaryLanguage {
        case .english: "English"
        case .german: "German"
        }
        let list = activities.map { "- \($0.activity.descriptionText) (\($0.minutes) minutes)" }
        return SummaryRequest(instructions: "\(book.summaryPrompt)\n\nYou MUST respond in \(language).",
                              prompt: "Activities:\n\(list.joined(separator: "\n"))")
    }
}
