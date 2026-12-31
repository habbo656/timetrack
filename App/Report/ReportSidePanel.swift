import SwiftUI
import TimetrackCore

/// Summary of the visible period: per Day, per Project: rounded duration, Project Summary, Activities.
struct ReportSidePanel: View {
    let model: ReportModel
    let period: ReportPeriod
    /// The Days shown (weekend possibly hidden).
    let days: [DayGroup]
    /// All Days of the period: totals count every Time Entry, whether or not its Day is shown.
    let periodReport: PeriodReport
    private var periodDays: [DayGroup] { periodReport.days }
    @Environment(ReportEditing.self) private var editing
    /// Why the last "Copy" copied nothing.
    @State private var exportNotice: String?

    var body: some View {
        VStack(spacing: 0) {
            totals
            Divider()
            // The Day view shows its Day in any case, and no totals, which would repeat its cards.
            ReportList(days: period == .day ? days : days.filter { !$0.projects.isEmpty },
                       projectTotals: period == .day ? [] : periodReport.projectTotals)
                // Another period starts at the top, with the initial cards expanded.
                .id(PeriodID(period: period, start: periodDays.first?.day))
        }
    }

    private struct PeriodID: Hashable {
        let period: ReportPeriod
        let start: Date?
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
                Button("Summarize", systemImage: editing.store.summarizesWithModel ? "sparkles" : "list.bullet") { editing.store.summarize(days: days.map(\.day)) }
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
        .onChange(of: editing.store.exportTemplate.stored) { exportNotice = nil }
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
        case .checking:
            HStack {
                ProgressView().controlSize(.small)
                Text("Looking for the language model…").font(.callout)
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
                   comment: "Notice after creating Project Summaries without the language model")
        case .unavailable(.deviceNotEligible):
            String(localized: "This Mac does not support Apple Intelligence, so the Activities are listed instead.",
                   comment: "Notice after creating Project Summaries without the language model")
        case .unavailable(.ollama(.notReachable)):
            String(localized: "Ollama cannot be reached, so the Activities are listed instead. Check that it is running, and its address in Settings.",
                   comment: "Notice after creating Project Summaries without the language model")
        case .unavailable(.ollama(.needsHTTPS)):
            String(localized: "macOS refuses the unencrypted connection to Ollama, so the Activities are listed instead. Enter an address that starts with https:// in Settings.",
                   comment: "Notice after creating Project Summaries without the language model")
        case .unavailable(.ollama(.notOllama)):
            String(localized: "Ollama does not answer at its address, so the Activities are listed instead. Check the address in Settings.",
                   comment: "Notice after creating Project Summaries without the language model")
        case .unavailable(.ollama(.noModelSelected)):
            String(localized: "No Ollama model is selected, so the Activities are listed instead. Select one in Settings.",
                   comment: "Notice after creating Project Summaries without the language model")
        case let .unavailable(.ollama(.modelMissing(model))):
            String(localized: "Ollama does not have the model \(model), so the Activities are listed instead. Select another one in Settings.",
                   comment: "Notice after creating Project Summaries without the language model")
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

/// The Project totals and the Days' cards. Follows the clicks in the calendar.
private struct ReportList: View {
    let days: [DayGroup]
    let projectTotals: [ProjectTotalRow]
    @Environment(ReportEditing.self) private var editing
    /// The cards whose Activities the user expanded or collapsed.
    @State private var expansions: [ProjectGroup.ID: Bool] = [:]
    /// The click whose card is highlighted at the moment.
    @State private var highlighted: ReportEditing.Reveal?

    var body: some View {
        ScrollViewReader { list in
            ScrollView {
                // Not lazy: a lazy stack cannot scroll to a card it has not built yet.
                VStack(alignment: .leading, spacing: 16) {
                    if !projectTotals.isEmpty { ProjectTotals(rows: projectTotals) }
                    if days.isEmpty { NoTimeTracked() }
                    ForEach(days) { day in
                        DaySection(day: day, highlightedCard: highlighted?.card, expansion: expansion(of:)).id(day.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
            .onChange(of: editing.reveal) { _, reveal in
                guard let reveal, days.contains(where: { $0.day == reveal.day }) else { return }
                withAnimation {
                    // A card moves only as far as needed to be visible.
                    if let card = reveal.card { list.scrollTo(card) } else { list.scrollTo(reveal.day, anchor: .top) }
                    highlighted = reveal
                }
            }
            .task(id: highlighted) {
                guard highlighted != nil else { return }
                try? await Task.sleep(for: .seconds(1.2))
                if !Task.isCancelled { withAnimation(.easeOut(duration: 0.5)) { highlighted = nil } }
            }
        }
    }

    /// Whether a card's Activities are shown: until the user decides, only where no Project Summary tells about them.
    private func expansion(of group: ProjectGroup) -> Binding<Bool> {
        Binding {
            expansions[group.id] ?? (group.summary == nil || LaunchOptions.expandsActivities)
        } set: { isExpanded in
            for id in isOptionPressed ? days.flatMap(\.projects).map(\.id) : [group.id] { expansions[id] = isExpanded }
        }
    }
}

/// Whether the current click expands or collapses all items alike.
@MainActor private var isOptionPressed: Bool { NSApp.currentEvent?.modifierFlags.contains(.option) == true }

/// Each Project's time over the whole period, below a bar with the Project Shares.
private struct ProjectTotals: View {
    let rows: [ProjectTotalRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Nothing to draw when all times round to zero.
            if rows.contains(where: { $0.share > 0 }) {
                ProjectShareBar(shares: rows.map { ($0.project, $0.share) })
                    .accessibilityHidden(true)
            }
            ForEach(rows) { row in
                ProjectHeading(project: row.project, minutes: row.minutes)
                    .accessibilityElement(children: .combine)
            }
        }
        // In line with the cards' content.
        .padding(.horizontal, 10)
    }
}

/// A Project's colour, name and time.
private struct ProjectHeading: View {
    let project: ProjectValue?
    let minutes: Int

    var body: some View {
        HStack {
            Circle().fill(Color.project(project)).frame(width: 9, height: 9)
            Text(Format.projectName(project)).fontWeight(.semibold)
            Spacer()
            Text(Format.duration(minutes: minutes)).font(.body.monospacedDigit().weight(.semibold))
        }
    }
}

private struct NoTimeTracked: View {
    var body: some View {
        Text("No time tracked").font(.callout).foregroundStyle(.tertiary)
    }
}

private struct DaySection: View {
    let day: DayGroup
    let highlightedCard: ProjectGroup.ID?
    let expansion: (ProjectGroup) -> Binding<Bool>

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
                NoTimeTracked()
            }
            ForEach(day.projects) { project in
                ProjectCard(day: day.day, group: project, isHighlighted: project.id == highlightedCard,
                            showsActivities: expansion(project))
                    .id(project.id)
            }
        }
    }
}

private struct ProjectCard: View {
    let day: Date
    let group: ProjectGroup
    let isHighlighted: Bool
    @Binding var showsActivities: Bool
    @Environment(ReportEditing.self) private var editing
    @State private var isHovered = false
    /// The Activities whose Time Entries are shown.
    @State private var expandedActivities: Set<ActivityValue.ID> = []
    @FocusState private var isEditorFocused: Bool
    /// The Project Summary while it is edited in place.
    private var draft: SummaryDraft? { editing.store.summaryDrafts[group.id] }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProjectHeading(project: group.project, minutes: group.roundedMinutes)
            if let draft { summaryEditor(draft) } else { summary }
            Divider()
            DisclosureGroup(isExpanded: $showsActivities) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(group.activities) { activity in
                        ActivityRow(day: day, group: activity, showsTimeEntries: expansion(of: activity))
                    }
                }
                .padding(.top, 4)
                .padding(.leading, 12)
            } label: {
                Text("\(group.activities.count) Activities")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation { showsActivities.toggle() } }
                    .help("Option-click expands or collapses all")
            }
        }
        .padding(10)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.accentColor.opacity(0.15))
                .strokeBorder(Color.accentColor, lineWidth: 1.5)
                .opacity(isHighlighted ? 1 : 0)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .contextMenu {
            // While it is edited, the Project Summary has only "Save" and "Cancel".
            if draft == nil {
                Button(regenerateTitle, action: regenerate).disabled(isSummarizing)
                Button("Copy Project Summary", action: copySummary).disabled(group.summary == nil)
                Button("Edit Project Summary", action: beginEditing)
            }
        }
    }

    /// Whether an Activity's Time Entries are shown; with the Option key, a change applies to all Activities of the card.
    private func expansion(of activity: ActivityGroup) -> Binding<Bool> {
        Binding {
            expandedActivities.contains(activity.id)
        } set: { isExpanded in
            let ids = isOptionPressed ? group.activities.map(\.id) : [activity.id]
            if isExpanded { expandedActivities.formUnion(ids) } else { expandedActivities.subtract(ids) }
        }
    }

    private var isSummarizing: Bool { editing.store.summarizer.phase != .idle }

    private var regenerateTitle: LocalizedStringKey {
        group.summary == nil ? "Create Project Summary" : "Regenerate Project Summary"
    }

    private func regenerate() {
        editing.regenerateSummary(group.summary, at: .init(day: day, project: group.project))
    }

    private func copySummary() {
        if let summary = group.summary { Clipboard.copy(summary.markdown) }
    }

    private var summary: some View {
        HStack(alignment: .top) {
            Group {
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
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .opensOnDoubleClick(beginEditing)
            // Always offered where the Project Summary is missing.
            IconButton(symbol: "arrow.clockwise", help: regenerateTitle, isVisible: isHovered || group.summary == nil, action: regenerate)
                .disabled(isSummarizing)
            let copy = IconButton(symbol: "doc.on.doc", help: "Copy Project Summary", isVisible: isHovered, action: copySummary)
            // Keeps its place while there is nothing to copy, so that the button before it does not move.
            if group.summary == nil { copy.hidden() } else { copy }
            IconButton(symbol: "pencil", help: "Edit Project Summary", isVisible: isHovered, action: beginEditing)
        }
    }

    private func beginEditing() {
        editing.store.editSummary(group.id, text: group.summary?.bullets.joined(separator: "\n") ?? "")
        // Once the editor is there.
        Task { isEditorFocused = true }
    }

    private func summaryEditor(_ draft: SummaryDraft) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: Bindable(draft).text)
                .focused($isEditorFocused)
                .font(.callout)
                .scrollContentBackground(.hidden)
                .padding(4)
                .frame(height: 90)
                .background(.background, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.separator))
            HStack {
                Text("One bullet point per line").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { editing.store.discardSummaryDraft(group.id) }
                    // Pressed elsewhere in the Report, Esc must not discard a draft left open.
                    .keyboardShortcut(isEditorFocused ? .cancelAction : nil)
                Button("Save") { editing.store.saveSummaryDraft(group.id) }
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
    @Binding var showsTimeEntries: Bool
    @State private var isHovered = false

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
                    .opensOnDoubleClick { editing.open(.edit(segment.entry)) }
                    .accessibilityLabel(Text(verbatim: "\(group.activity.description), \(segment.timeRange), \(Format.duration(minutes: segment.minutes))"))
                    .contextMenu { TimeEntryMenu(segment: segment) }
                }
            }
            .padding(.leading, 4)
            // Keeps the rows' own labels apart from the one below.
            .accessibilityElement(children: .contain)
        } label: {
            HStack {
                HStack {
                    Text(group.activity.description).font(.callout)
                    Spacer()
                    Text(Format.duration(minutes: group.minutes)).font(.callout.monospacedDigit())
                }
                .contentShape(Rectangle())
                .opensOnDoubleClick(press: edit) {
                    if onlyTimeEntry == nil { withAnimation { showsTimeEntries.toggle() } } else { edit() }
                }
                IconButton(symbol: "pencil", help: onlyTimeEntry == nil ? "Edit Activity" : "Edit Time Entry", isVisible: isHovered,
                           action: edit)
            }
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .contextMenu {
                if let onlyTimeEntry {
                    Button("Edit Time Entry…") { editing.open(.edit(onlyTimeEntry)) }
                }
                Button("Edit Activity…") { editing.open(.changeActivity(group.activity)) }
                Divider()
                Button("Delete on This Day", role: .destructive) { editing.delete(group.activity, on: day) }
            }
        }
        .accessibilityLabel(Text(verbatim: group.activity.description))
    }

    /// The Activity's Time Entry on this Day, unless it has several.
    private var onlyTimeEntry: TimeEntryValue? {
        group.segments.count == 1 ? group.segments[0].entry : nil
    }

    /// With its times where there is only one Time Entry; otherwise the Activity for all of them.
    private func edit() {
        editing.open(onlyTimeEntry.map { .edit($0) } ?? .changeActivity(group.activity))
    }
}

/// A small button with only a symbol. An invisible one keeps its place, and VoiceOver still reaches it: only the symbol
/// is transparent, since a transparent button would leave the accessibility tree.
private struct IconButton: View {
    let symbol: String
    let help: LocalizedStringKey
    let isVisible: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: symbol).opacity(isVisible ? 1 : 0) }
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
