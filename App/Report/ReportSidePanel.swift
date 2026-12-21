import SwiftUI
import TimetrackMockData

/// Summary of the visible period: per Day, per Project: rounded duration, Project Summary, Activities.
struct ReportSidePanel: View {
    let model: ReportPrototypeModel
    /// The Days shown (weekend possibly hidden).
    let days: [DayGroup]
    /// All Days of the period: totals count every Time Entry, whether or not its Day is shown.
    let periodDays: [DayGroup]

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
        return VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                GridRow {
                    Figure(label: "Tracked", value: Format.duration(minutes: tracked))
                    Figure(label: "Target", value: Format.duration(minutes: target))
                    Figure(label: "Difference", value: Format.duration(minutes: tracked - target, signed: true),
                           tint: tracked - target < 0 ? .red : .green)
                    Figure(label: "Overtime Balance", value: Format.duration(minutes: model.data.overtimeBalanceMinutes, signed: true),
                           tint: model.data.overtimeBalanceMinutes < 0 ? .red : .green)
                }
            }
            HStack {
                // No function in the prototype (Summarize: #25, Copy: #26).
                Button("Summarize", systemImage: "sparkles") {}
                Button("Copy", systemImage: "doc.on.doc") {}
                Spacer()
            }
            .controlSize(.small)
        }
        .padding(12)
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
                    ActivityRow(group: activity)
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
            EditButton(help: "Edit Project Summary", action: beginEditing)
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
                    .contextMenu { TimeEntryMenu(entry: segment.entry) }
                }
            }
            .padding(.leading, 4)
        } label: {
            HStack {
                Text(group.activity.description).font(.callout)
                Spacer()
                Text(Format.duration(minutes: group.minutes)).font(.callout.monospacedDigit())
                EditButton(help: "Edit Activity") { editing.open(.changeActivity(group.activity)) }
            }
            .contentShape(Rectangle())
            .contextMenu {
                Button("Edit Activity…") { editing.open(.changeActivity(group.activity)) }
            }
        }
    }
}

/// A small pencil button.
private struct EditButton: View {
    let help: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: "pencil") }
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
