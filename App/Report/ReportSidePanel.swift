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
                ProjectCard(group: project)
            }
        }
    }
}

private struct ProjectCard: View {
    let group: ProjectGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle().fill(Color.project(group.project)).frame(width: 9, height: 9)
                Text(Format.projectName(group.project)).fontWeight(.semibold)
                Spacer()
                Text(Format.duration(minutes: group.roundedMinutes))
                    .font(.body.monospacedDigit().weight(.semibold))
            }
            summary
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

    @ViewBuilder private var summary: some View {
        if let summary = group.summary {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    if summary.isEdited { Badge(text: "Edited", color: .blue) }
                    if summary.isOutdated { Badge(text: "Outdated", color: .orange) }
                }
                ForEach(summary.bullets, id: \.self) { bullet in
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
}

private struct ActivityRow: View {
    let group: ActivityGroup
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
                }
            }
            .padding(.leading, 4)
        } label: {
            HStack {
                Text(group.activity.description).font(.callout)
                Spacer()
                Text(Format.duration(minutes: group.minutes)).font(.callout.monospacedDigit())
            }
        }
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
