import SwiftUI
import TimetrackCore

/// The Export Template with its error, if it has one, and the help on its variables.
struct ExportSettings: View {
    @Bindable var store: PrototypeStore

    var body: some View {
        Form {
            Section {
                LongTextRow("Export Template", text: $store.exportTemplate,
                            default: ProjectBook.defaultExportTemplate(store.summaryLanguage), font: .callout.monospaced())
                if let error = ProjectBook.exportTemplateError(store.exportTemplate) {
                    NoticeLabel(text: String(localized: "Export Template, \(error.message)",
                                             comment: "Notice in Settings; the error starts with its line, as in “line 3: …”"))
                }
            } footer: {
                Text("“Copy” in the Report writes the visible period as Markdown with this template. Dates and the default template use the language of the Project Summaries.")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Help") { ExportTemplateHelp() }
        }
    }
}

/// Explains the template language and every variable of `ProjectBook.markdownExport`.
private struct ExportTemplateHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            group("Syntax", [
                ("{{name}}", "Inserts a text"),
                ("{{#name}} … {{/name}}", "Repeats its content for each item of a list, or shows it if the condition is met or the text is not empty"),
                ("{{^name}} … {{/name}}", "Shows its content if the list or text is empty or the condition is not met"),
            ])
            group("Everywhere", [
                ("{{#isDay}} {{#isWeek}} {{#isMonth}}", "Shows its content only for that period"),
                ("{{#days}}", "Repeats for each Day with tracked time"),
            ])
            group("In {{#days}}", [
                ("{{date}}", "The Day's date"),
                ("{{tracked}} {{target}} {{difference}}", "Tracked time, Target Hours and their difference"),
                ("{{#isDayOff}}", "Shows its content only on a Day Off"),
                ("{{#projects}}", "Repeats for each Project"),
                ("{{#activities}}", "Repeats for each Activity"),
                ("{{#timeEntries}}", "Repeats for each Time Entry, by start"),
            ])
            group("In {{#projects}}, {{#activities}} and {{#timeEntries}}", [
                ("{{project}} {{projectDescription}}", "The Project's name and description"),
                ("{{duration}}", "The duration, rounded only for a Project"),
            ])
            group("In {{#projects}}", [
                ("{{#summary}} {{bullet}}", "Repeats for each bullet point of the Project Summary; its text"),
                ("{{#activities}}", "Repeats for each Activity of the Project"),
            ])
            group("In {{#activities}} and {{#timeEntries}}", [
                ("{{activity}}", "The Activity's description"),
                ("{{start}} {{end}}", "Start and end, only in {{#timeEntries}}"),
            ])
        }
        .textSelection(.enabled)
    }

    private func group(_ title: LocalizedStringKey, _ rows: [(name: String, help: LocalizedStringKey)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).fontWeight(.semibold)
            ForEach(rows, id: \.name) { row in
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: row.name).font(.callout.monospaced())
                    Text(row.help).font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }
}

extension ExportTemplateError {
    /// Starts in lower case with the line, to follow the template's name.
    var message: String {
        switch reason {
        case .unclosedTag:
            String(localized: "line \(line): “{{” has no “}}” on the same line.", comment: "Export Template error")
        case let .unknownName(name):
            String(localized: "line \(line): there is no variable “\(name)” here.", comment: "Export Template error")
        case let .needsSection(name):
            String(localized: "line \(line): “\(name)” is not a text. Use {{#\(name)}} … {{/\(name)}}.", comment: "Export Template error")
        case let .unclosedSection(name):
            String(localized: "line \(line): {{#\(name)}} or {{^\(name)}} is never closed with {{/\(name)}}.", comment: "Export Template error")
        case let .unexpectedEnd(name):
            String(localized: "line \(line): {{/\(name)}} does not close the section opened last.", comment: "Export Template error")
        }
    }
}
