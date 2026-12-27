import Foundation
import SwiftData

/// The language Project Summaries are written in, independent of the UI language.
public enum SummaryLanguage: String, CaseIterable, Sendable {
    case english, german
}

/// A Project Summary as stored: one per Day and Project.
@Model
final class StoredProjectSummary {
    /// The Day as its calendar date (`Calendar.dayNumber`), like Days Off.
    private(set) var day: Int
    /// `nil`: No Project.
    private(set) var projectID: UUID?
    var bullets: [String]
    var isEdited: Bool
    /// The Plain List (GLOSSARY.md), stored while the language model was unavailable or turned off.
    var isPlainList: Bool
    /// `ProjectBook.summarySource` when the summary was written; it is outdated once that differs.
    var source: String

    init(day: Int, projectID: UUID?, bullets: [String], isEdited: Bool, isPlainList: Bool, source: String) {
        self.day = day
        self.projectID = projectID
        self.bullets = bullets
        self.isEdited = isEdited
        self.isPlainList = isPlainList
        self.source = source
    }
}

/// What was done for one Project (or No Project) on one Day, in bullet points.
public struct ProjectSummary: Equatable, Sendable {
    public let bullets: [String]
    /// Written or changed by hand: never overwritten unless the user asks for this one.
    public let isEdited: Bool
    /// The Plain List (GLOSSARY.md) instead of the language model's text.
    public let isPlainList: Bool
    /// The Day's Time Entries of the Project changed since it was written.
    public let isOutdated: Bool

    public init(bullets: [String], isEdited: Bool, isPlainList: Bool, isOutdated: Bool) {
        self.bullets = bullets
        self.isEdited = isEdited
        self.isPlainList = isPlainList
        self.isOutdated = isOutdated
    }
}

/// Project Summaries (spec #5, stories 65 to 76). Generating them: `Summarizer`.
extension ProjectBook {
    /// Stores a Project Summary written by hand, one bullet per line; an empty text removes it and an unchanged one
    /// keeps it as it is.
    public func setProjectSummary(_ text: String, day: Date, project: Project?, calendar: Calendar) throws {
        let bullets = Self.bullets(in: text.components(separatedBy: .newlines))
        let stored = storedSummary(day: calendar.dayNumber(day), projectID: project?.id)
        if let stored, stored.bullets == bullets { return }
        guard !bullets.isEmpty else {
            if let stored { context.delete(stored) }
            return try save()
        }
        let source = Self.summarySource(summaryGroup(day: day, projectID: project?.id, calendar: calendar)?.activities ?? [])
        try storeSummary(bullets, day: day, projectID: project?.id, isEdited: true, source: source, calendar: calendar)
    }

    /// Stores a Project Summary as the language model would have written it, for demo data.
    public func setGeneratedProjectSummary(_ bullets: [String], day: Date, project: Project?, calendar: Calendar) throws {
        guard let group = summaryGroup(day: day, projectID: project?.id, calendar: calendar) else { return }
        try storeSummary(bullets, day: day, projectID: project?.id, source: Self.summarySource(group.activities), calendar: calendar)
    }

    // MARK: Internals

    /// Adds the Project Summary or replaces the stored one.
    func storeSummary(_ bullets: [String], day: Date, projectID: UUID?, isEdited: Bool = false, isPlainList: Bool = false,
                      source: String, calendar: Calendar) throws {
        let day = calendar.dayNumber(day)
        if let stored = storedSummary(day: day, projectID: projectID) {
            stored.bullets = bullets
            stored.isEdited = isEdited
            stored.isPlainList = isPlainList
            stored.source = source
        } else {
            context.insert(StoredProjectSummary(day: day, projectID: projectID, bullets: bullets, isEdited: isEdited,
                                                isPlainList: isPlainList, source: source))
        }
        try save()
    }

    /// The Project's group in the Report of this Day, the running Time Entry counted up to now; `nil` without tracked time.
    func summaryGroup(day: Date, projectID: UUID?, calendar: Calendar) -> ReportProject? {
        report(days: [day], calendar: calendar, roundingGridMinutes: 1, runningUntil: currentMinute)[0]
            .projects.first { $0.project?.id == projectID }
    }

    /// The stored Project Summaries of these Days.
    func storedSummaries(days: [Int]) -> [StoredProjectSummary] {
        (try? context.fetch(FetchDescriptor<StoredProjectSummary>(predicate: #Predicate { days.contains($0.day) }))) ?? []
    }

    private func storedSummary(day: Int, projectID: UUID?) -> StoredProjectSummary? {
        storedSummaries(days: [day]).first { $0.projectID == projectID }
    }

    /// Does not save.
    func deleteSummaries(of project: Project) {
        let id: UUID? = project.id
        let summaries = (try? context.fetch(FetchDescriptor<StoredProjectSummary>(predicate: #Predicate { $0.projectID == id }))) ?? []
        for summary in summaries { context.delete(summary) }
    }

    /// The state of the Time Entries a Project Summary describes: each one's times on the Day and its Activity. The
    /// running one has no end yet, so its growing does not count as a change.
    static func summarySource(_ activities: [ReportActivity]) -> String {
        activities.flatMap { activity in
            activity.segments.map { segment in
                let isOpen = segment.isRunning && !segment.reachesEndOfDay
                let end = isOpen ? "running" : "\(Int(segment.end.timeIntervalSince1970))"
                return "\(Int(segment.start.timeIntervalSince1970))-\(end) \(activity.activity.descriptionText)"
            }
        }
        .sorted().joined(separator: "\n")
    }

    /// The non-empty lines without surrounding spaces and list markers.
    static func bullets(in lines: [String]) -> [String] {
        lines.map { line in
            let line = line.trimmingCharacters(in: .whitespaces)
            let marker = ["• ", "- ", "* "].first(where: line.hasPrefix)
            return String(line.dropFirst(marker?.count ?? 0)).trimmingCharacters(in: .whitespaces)
        }
        .filter { !$0.isEmpty }
    }

    // MARK: Settings

    /// Instruction to the language model, not UI text: the same in every UI language. Written for a work description that
    /// a customer reads. No example activities in it: the model copies them, issue numbers included, into the summaries.
    /// The Scrum meetings are named because it otherwise translates "Daily". Asked for at least two bullet points, it
    /// invents work on Days with a single Activity.
    public static let defaultSummaryPrompt = """
        You write the work description of an IT project for the customer. Summarize the activities of one project on one \
        day as one to eight bullet points, never more than there are activities, those with the longest duration first.
        Rephrase each activity as a short, precise and professional description of the work.

        Rules:
        - Never mention people: no names, and not for whom, with whom or instead of whom the work was done.
        - Never mention illness, absence, mistakes of others, blame, emotions or private matters.
        - Replace casual wording with neutral, factual wording.
        - Leave out breaks, sorting emails and private errands, unless there is nothing else.
        - Keep issue numbers, product names and other references exactly as written.
        - Copy every English technical term and Scrum meeting name (Daily, Planning, Refinement, Review, Retro) unchanged \
        into the bullet point, also when you respond in another language.
        - Correct spelling mistakes.
        - Do not mention durations.
        - Change only the wording: do not interpret the activities and do not add anything that is not in them.
        """

    /// Whether the language model writes Project Summaries (default on); otherwise they are Plain Lists. Changed through
    /// `Summarizer.setSummarizesWithModel`, since it affects a run.
    public var summarizesWithModel: Bool {
        storedSettings?.summarizesWithModel ?? true
    }

    func setSummarizesWithModel(_ usesModel: Bool) throws {
        settingsForChange.summarizesWithModel = usesModel
        try save()
    }

    /// Default English.
    public var summaryLanguage: SummaryLanguage {
        storedSettings?.summaryLanguage.flatMap(SummaryLanguage.init) ?? .english
    }

    public func setSummaryLanguage(_ language: SummaryLanguage) throws {
        settingsForChange.summaryLanguage = language.rawValue
        try save()
    }

    /// The Summary Prompt. Changing it leaves existing Project Summaries as they are.
    public var summaryPrompt: String {
        storedSettings?.summaryPrompt ?? Self.defaultSummaryPrompt
    }

    /// The default is stored as "not set", so that a better default of a later version applies.
    public func setSummaryPrompt(_ prompt: String) throws {
        settingsForChange.summaryPrompt = prompt == Self.defaultSummaryPrompt ? nil : prompt
        try save()
    }
}
