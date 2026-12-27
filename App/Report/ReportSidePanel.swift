import SwiftUI
import TimetrackCore
import TimetrackMockData

/// Summary of the visible period: per Day, per Project: rounded duration, Project Summary, Activities.
struct ReportSidePanel: View {
    let model: ReportPrototypeModel
    let period: ReportPeriod
    /// The Days shown (weekend possibly hidden).
    let days: [DayGroup]
    /// All Days of the period: totals count every Time Entry, whether or not its Day is shown.
    let periodDays: [DayGroup]
    @Environment(ReportEditing.self) private var editing
    /// Why the last "Copy" copied nothing.
    @State private var exportNotice: String?

    var body: some View {
        VStack(spacing: 0) {
            totals
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(days) { day in
                        DaySection(day: day)
                    }
                }
                .padding(12)
            }
        }
    }

    private var totals: some View {
        let tracked = periodDays.reduce(0) { $0 + $1.trackedMinutes }
        let target = periodDays.reduce(0) { $0 + $1.targetMinutes }
        let balance = model.overtimeBalanceMinutes
        let start = model.overtimeStart
        let startDate = start.date.formatted(date: .long, time: .omitted)
        let openingBalance = Format.duration(minutes: start.openingBalanceMinutes, signed: true)
        return VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                GridRow {
                    Figure(label: "Tracked", value: Format.duration(minutes: tracked))
                    Figure(label: "Target", value: Format.duration(minutes: target))
                    Figure(label: "Difference", value: Format.duration(minutes: tracked - target, signed: true),
                           tint: tracked - target < 0 ? .red : .green)
                    Figure(label: "Overtime Balance", value: Format.duration(minutes: balance, signed: true),
                           tint: balance < 0 ? .red : .green)
                        .contentShape(Rectangle())
                        .help("Since \(startDate), starting with \(openingBalance)")
                }
            }
            HStack {
                Button("Summarize", systemImage: "sparkles") { editing.store.summarize(days: days.map(\.day)) }
                    .disabled(editing.store.summarizer.phase != .idle)
                Button("Copy", systemImage: "doc.on.doc", action: copy)
                    .disabled(days.allSatisfy(\.projects.isEmpty))
                    .help("Copy the Report as Markdown")
                if period != .month {
                    // All Days of the period, like the totals above.
                    let gapDays = periodDays.map(\.day)
                    Button("Fill Gaps…", systemImage: "arrow.right.and.line.vertical.and.arrow.left") { editing.previewGaps(days: gapDays) }
                        .disabled(editing.store.gapFills(days: gapDays).isEmpty)
                        .help("Fill gaps shorter than \(editing.store.settings.gapLimitMinutes) min between Time Entries")
                }
                Spacer()
            }
            .controlSize(.small)
            SummarizerStatus(summarizer: editing.store.summarizer)
            if let exportNotice {
                NoticeLabel(text: exportNotice).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .onChange(of: editing.store.exportTemplate) { exportNotice = nil }
        .onChange(of: days.map(\.day)) { exportNotice = nil }
    }

    /// Puts the Days shown on the clipboard as Markdown; without any text, the clipboard keeps its content.
    private func copy() {
        do throws(ExportTemplateError) {
            let text = try model.markdown(days: days.map(\.day), period: period)
            guard !text.isEmpty else {
                exportNotice = String(localized: "Nothing was copied: the Export Template produces no text for this period.",
                                      comment: "Notice after Copy")
                return
            }
            Clipboard.copy(text)
            exportNotice = nil
        } catch {
            exportNotice = String(localized: "Nothing was copied. Export Template, \(error.message)",
                                  comment: "Notice after Copy; the error starts with its line, as in “line 3: …”")
        }
    }
}

/// What "Summarize" is doing, or what the user should know about its last run.
private struct SummarizerStatus: View {
    let summarizer: Summarizer

    var body: some View {
        switch summarizer.phase {
        case .idle:
            if let notice = summarizer.notice {
                NoticeLabel(text: Self.text(notice)).fixedSize(horizontal: false, vertical: true)
            }
        case .preparing:
            HStack {
                ProgressView().controlSize(.small)
                Text("Model is being prepared…").font(.callout)
                Button("Cancel") { summarizer.cancelPreparing() }
                    .controlSize(.small)
            }
        case let .generating(done, total):
            HStack {
                ProgressView().controlSize(.small)
                Text("Summarizing \(done + 1) of \(total)…").font(.callout.monospacedDigit())
            }
        }
    }

    private static func text(_ notice: Summarizer.Notice) -> String {
        switch notice {
        case .unavailable(.appleIntelligenceOff):
            String(localized: "Apple Intelligence is turned off, so the Activities are listed instead. You can turn it on in System Settings.",
                   comment: "Notice after Summarize without the language model")
        case .unavailable(.deviceNotEligible):
            String(localized: "This Mac does not support Apple Intelligence, so the Activities are listed instead.",
                   comment: "Notice after Summarize without the language model")
        case .kept(.appleIntelligenceOff):
            String(localized: "Apple Intelligence is turned off, so the Project Summary stays as it is. You can turn it on in System Settings.",
                   comment: "Notice after regenerating without the language model")
        case .kept(.deviceNotEligible):
            String(localized: "This Mac does not support Apple Intelligence, so the Project Summary stays as it is.",
                   comment: "Notice after regenerating without the language model")
        case let .failed(count):
            String(localized: "Project Summaries that could not be generated: \(count)", comment: "Notice after Summarize")
        }
    }
}

private struct Figure: View {
    let label: LocalizedStringKey
    let value: String
    var tint: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(verbatim: value).font(.title3.monospacedDigit().weight(.semibold)).foregroundStyle(tint)
        }
    }
}

private struct DaySection: View {
    let day: DayGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(day.day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                    .font(.headline)
                if day.isDayOff {
                    Badge(text: "Day Off", color: .secondary)
                }
                Spacer()
                Text(verbatim: "\(Format.duration(minutes: day.trackedMinutes)) / \(Format.duration(minutes: day.targetMinutes))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if day.projects.isEmpty {
                Text("No time tracked").font(.callout).foregroundStyle(.tertiary)
            }
            ForEach(day.projects) { project in
                ProjectCard(day: day.day, group: project)
            }
        }
    }
}

private struct ProjectCard: View {
    let day: Date
    let group: ProjectGroup
    @Environment(ReportEditing.self) private var editing
    /// The Project Summary's text while it is edited in place, one bullet per line.
    @State private var draft: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle().fill(Color.project(group.project)).frame(width: 9, height: 9)
                Text(Format.projectName(group.project)).fontWeight(.semibold)
                Spacer()
                Text(Format.duration(minutes: group.roundedMinutes))
                    .font(.body.monospacedDigit().weight(.semibold))
            }
            if draft != nil { summaryEditor } else { summary }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                ForEach(group.activities) { activity in
                    ActivityRow(day: day, group: activity)
                }
            }
        }
        .padding(10)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
    }

    private var summary: some View {
        HStack(alignment: .top) {
            if let summary = group.summary {
                VStack(alignment: .leading, spacing: 3) {
                    if summary.isEdited || summary.isOutdated {
                        HStack(spacing: 4) {
                            if summary.isEdited { Badge(text: "Edited", color: .blue) }
                            if summary.isOutdated { Badge(text: "Outdated", color: .orange) }
                        }
                    }
                    ForEach(Array(summary.bullets.enumerated()), id: \.offset) { _, bullet in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(verbatim: "•")
                            Text(bullet)
                        }
                        .font(.callout)
                    }
                }
            } else {
                Text("No Project Summary yet").font(.callout).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            if let summary = group.summary {
                IconButton(symbol: "arrow.clockwise", help: "Regenerate Project Summary") {
                    editing.regenerateSummary(summary, at: .init(day: day, project: group.project))
                }
                .disabled(editing.store.summarizer.phase != .idle)
                IconButton(symbol: "doc.on.doc", help: "Copy Project Summary") { Clipboard.copy(summary.markdown) }
            }
            IconButton(symbol: "pencil", help: "Edit Project Summary", action: beginEditing)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: beginEditing)
    }

    private func beginEditing() {
        draft = group.summary?.bullets.joined(separator: "\n") ?? ""
    }

    private var summaryEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: Binding(get: { draft ?? "" }, set: { draft = $0 }))
                .font(.callout)
                .scrollContentBackground(.hidden)
                .padding(4)
                .frame(height: 90)
                .background(.background, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.separator))
            HStack {
                Text("One bullet point per line").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { draft = nil }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    editing.saveSummary(draft ?? "", day: day, project: group.project)
                    draft = nil
                }
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.small)
        }
    }
}

private struct ActivityRow: View {
    let day: Date
    let group: ActivityGroup
    @Environment(ReportEditing.self) private var editing
    @State private var showsTimeEntries = false

    var body: some View {
        DisclosureGroup(isExpanded: $showsTimeEntries) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(group.segments) { segment in
                    HStack {
                        Text(segment.timeRange)
                        Spacer()
                        Text(Format.duration(minutes: segment.minutes))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { editing.open(.edit(segment.entry)) }
                    .contextMenu { TimeEntryMenu(segment: segment) }
                }
            }
            .padding(.leading, 4)
        } label: {
            HStack {
                Text(group.activity.description).font(.callout)
                Spacer()
                Text(Format.duration(minutes: group.minutes)).font(.callout.monospacedDigit())
                IconButton(symbol: "pencil", help: onlyTimeEntry == nil ? "Edit Activity" : "Edit Time Entry", action: edit)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                if onlyTimeEntry == nil { withAnimation { showsTimeEntries.toggle() } } else { edit() }
            }
            .contextMenu {
                Button("Edit Activity…") { editing.open(.changeActivity(group.activity)) }
                Divider()
                Button("Delete on This Day", role: .destructive) { editing.delete(group.activity, on: day) }
            }
        }
    }

    /// The Activity's Time Entry on this Day, unless it has several.
    private var onlyTimeEntry: MockTimeEntry? {
        group.segments.count == 1 ? group.segments[0].entry : nil
    }

    /// With its times where there is only one Time Entry; otherwise the Activity for all of them.
    private func edit() {
        editing.open(onlyTimeEntry.map { .edit($0) } ?? .changeActivity(group.activity))
    }
}

/// A small button with only a symbol.
private struct IconButton: View {
    let symbol: String
    let help: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .help(help)
            .accessibilityLabel(help)
    }
}

private struct Badge: View {
    let text: LocalizedStringKey
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: Capsule())
    }
}
