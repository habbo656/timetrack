import Foundation

/// The kind of period a Report shows.
public enum ReportPeriod: String, CaseIterable, Identifiable, Sendable {
    case day, week, month
    public var id: Self { self }
}

/// Durations as hours and minutes.
public enum DurationFormat {
    /// "7:45"; with `signed`, "+0:15" / "−1:30".
    public static func text(minutes: Int, signed: Bool = false) -> String {
        let sign = minutes < 0 ? "−" : (signed ? "+" : "")
        let value = abs(minutes)
        return "\(sign)\(value / 60):" + String(format: "%02d", value % 60)
    }
}

extension ProjectSummary {
    /// Only the bullet points, as a Markdown list.
    public var markdown: String {
        bullets.map { "- \($0)" }.joined(separator: "\n")
    }
}

/// The Report as Markdown (spec #5, story 86), written by the Export Template (GLOSSARY.md).
extension ProjectBook {
    /// The tracked Days among `days`, as the Report shows them (`report(days:…)`); Days without tracked time are left
    /// out. Dates and fixed words are in the summary language. Throws the `ExportTemplateError` of a faulty template.
    public func markdownExport(days: [Date], period: ReportPeriod, calendar: Calendar, roundingGridMinutes: Int,
                               runningUntil: Date) throws(ExportTemplateError) -> String {
        let template = try ExportTemplate(exportTemplate, variables: Self.exportVariables)
        let words = ExportWords(summaryLanguage)
        let report = report(days: days, calendar: calendar, roundingGridMinutes: roundingGridMinutes, runningUntil: runningUntil)
        let text = template.render([
            "isDay": .flag(period == .day),
            "isWeek": .flag(period == .week),
            "isMonth": .flag(period == .month),
            "days": .list(report.filter { !$0.projects.isEmpty }.map { Self.exportValues($0, words, calendar) }),
        ])
        // Sections that show nothing leave their surrounding blank lines behind.
        return text.replacing(/\n{3,}/, with: "\n\n").trimmingCharacters(in: .newlines)
    }

    /// The variables an Export Template can use. Its help in Settings (`ExportTemplateHelp`) explains all of them.
    private static var exportVariables: [String: ExportTemplate.Variable] {
        let project: [String: ExportTemplate.Variable] = ["project": .text, "projectDescription": .text, "duration": .text]
        let activity = project.merging(["activity": .text]) { $1 }
        return [
            "isDay": .flag, "isWeek": .flag, "isMonth": .flag,
            "days": .list([
                "date": .text, "tracked": .text, "target": .text, "difference": .text, "isDayOff": .flag,
                "projects": .list(project.merging(["summary": .list(["bullet": .text]), "activities": .list(activity)]) { $1 }),
                "activities": .list(activity),
                "timeEntries": .list(activity.merging(["start": .text, "end": .text]) { $1 }),
            ]),
        ]
    }

    /// The values of one Day's `exportVariables`.
    private static func exportValues(_ day: ReportDay, _ words: ExportWords, _ calendar: Calendar) -> [String: ExportTemplate.Value] {
        func duration(_ minutes: Int) -> ExportTemplate.Value { .text(DurationFormat.text(minutes: minutes)) }
        func names(_ project: Project?) -> [String: ExportTemplate.Value] {
            ["project": .text(project?.name ?? words.noProject), "projectDescription": .text(project?.descriptionText ?? "")]
        }
        func activities(_ project: ReportProject) -> [[String: ExportTemplate.Value]] {
            project.activities.map { activity in
                names(project.project).merging([
                    "activity": .text(activity.activity.descriptionText), "duration": duration(activity.minutes),
                ]) { $1 }
            }
        }
        let segments = day.projects.flatMap { $0.activities.flatMap(\.segments) }.sorted { $0.start < $1.start }
        return [
            "date": .text(words.date(day.day, calendar)),
            "tracked": duration(day.trackedMinutes),
            "target": duration(day.targetMinutes),
            "difference": .text(DurationFormat.text(minutes: day.trackedMinutes - day.targetMinutes, signed: true)),
            "isDayOff": .flag(day.isDayOff),
            "projects": .list(day.projects.map { project in
                names(project.project).merging([
                    "duration": duration(project.roundedMinutes),
                    "summary": .list((project.summary?.bullets ?? []).map { ["bullet": .text($0)] }),
                    "activities": .list(activities(project)),
                ]) { $1 }
            }),
            "activities": .list(day.projects.flatMap(activities)),
            "timeEntries": .list(segments.map { segment in
                names(segment.timeEntry.activity?.project).merging([
                    "activity": .text(segment.timeEntry.activity?.descriptionText ?? ""),
                    "start": .text(words.time(segment.start, calendar)),
                    "end": .text(segment.isRunning && !segment.reachesEndOfDay ? words.now : words.time(segment.end, calendar)),
                    "duration": duration(segment.minutes),
                ]) { $1 }
            }),
        ]
    }

    // MARK: Settings

    /// The Export Template of a user who has not changed it: a heading per Day, its Project Summaries and, for a Day or
    /// Week, a table of its Activities.
    public static func defaultExportTemplate(_ language: SummaryLanguage) -> String {
        let words = ExportWords(language)
        return """
            {{#days}}
            ## {{date}}

            \(words.tracked): {{tracked}} / \(words.target): {{target}}

            {{#projects}}
            ### {{project}}{{#projectDescription}} · {{projectDescription}}{{/projectDescription}} ({{duration}})

            {{#summary}}
            - {{bullet}}
            {{/summary}}

            {{/projects}}
            {{^isMonth}}
            | \(words.project) | \(words.activity) | \(words.duration) |
            | --- | --- | ---: |
            {{#activities}}
            | {{project}} | {{activity}} | {{duration}} |
            {{/activities}}

            {{/isMonth}}
            {{/days}}
            """
    }

    /// The template of `markdownExport`.
    public var exportTemplate: String {
        storedSettings?.exportTemplate ?? Self.defaultExportTemplate(summaryLanguage)
    }

    /// What is wrong with this template; `nil`: nothing.
    public static func exportTemplateError(_ template: String) -> ExportTemplateError? {
        do throws(ExportTemplateError) {
            _ = try ExportTemplate(template, variables: exportVariables)
            return nil
        } catch {
            return error
        }
    }

    /// A faulty template is stored too, so that the user can finish it later; `markdownExport` refuses it. The default
    /// is stored as "not set", so that it follows the summary language.
    public func setExportTemplate(_ template: String) throws {
        settingsForChange.exportTemplate = template == Self.defaultExportTemplate(summaryLanguage) ? nil : template
        try save()
    }
}

/// What the export says itself, in the summary language.
private struct ExportWords {
    let tracked, target, project, activity, duration, noProject, now: String
    private let locale: Locale

    init(_ language: SummaryLanguage) {
        switch language {
        case .english:
            (tracked, target, project, activity, duration) = ("Tracked", "Target", "Project", "Activity", "Duration")
            (noProject, now, locale) = ("No Project", "now", Locale(identifier: "en_GB"))
        case .german:
            (tracked, target, project, activity, duration) = ("Erfasst", "Soll", "Projekt", "Aktivität", "Dauer")
            (noProject, now, locale) = ("Ohne Projekt", "jetzt", Locale(identifier: "de_DE"))
        }
    }

    /// "Monday 14 December 2026"
    func date(_ day: Date, _ calendar: Calendar) -> String {
        day.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.wide).day().month(.wide).year())
    }

    /// "09:15"
    func time(_ moment: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: moment)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}
