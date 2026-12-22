import SwiftUI
import TimetrackMockData

/// Month grid, Monday first: each Day shows its tracked time and a bar with the coloured Project shares.
struct ReportMonthGrid: View {
    let model: ReportPrototypeModel
    let weeks: [[Date?]]
    /// The month's Days by their start, from one core query.
    let groups: [Date: DayGroup]
    /// Opens the clicked Day.
    let openDay: (Date) -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            VStack(spacing: 6) {
                ForEach(weeks.indices, id: \.self) { index in
                    HStack(spacing: 6) {
                        ForEach(Array(weeks[index].enumerated()), id: \.offset) { _, day in
                            if let day, let group = groups[model.calendar.startOfDay(for: day)] {
                                MonthDayCell(
                                    group: group,
                                    isToday: model.calendar.isDate(day, inSameDayAs: model.openedAt)
                                ) { openDay(day) }
                            } else {
                                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                    }
                }
            }
            .padding(8)
        }
    }

    private var header: some View {
        // Any row names the weekdays of its columns; take each column's first real Day.
        let columns = weeks.first?.indices.map { column in weeks.lazy.compactMap { $0[column] }.first } ?? []
        return HStack(spacing: 6) {
            ForEach(Array(columns.enumerated()), id: \.offset) { _, day in
                Text(verbatim: day?.formatted(.dateTime.weekday(.abbreviated)) ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }
}

private struct MonthDayCell: View {
    let group: DayGroup
    let isToday: Bool
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: group.day.formatted(.dateTime.day()))
                    .fontWeight(isToday ? .bold : .regular)
                    .foregroundStyle(isToday ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                Spacer(minLength: 0)
                if group.isDayOff {
                    Text("Day Off").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if !group.projects.isEmpty {
                    Text(verbatim: Format.duration(minutes: group.trackedMinutes))
                        .font(.title3.monospacedDigit().weight(.semibold))
                    ProjectShareBar(projects: group.projects)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(isHovered ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.background.secondary),
                        in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                if isToday { RoundedRectangle(cornerRadius: 6).strokeBorder(.tint, lineWidth: 1.5) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(Text(verbatim: tooltip))
    }

    /// One line per Project: "Acme · Acme Portal (3:30)".
    private var tooltip: String {
        group.projects
            .map { "\(Format.projectName($0.project)) (\(Format.duration(minutes: $0.roundedMinutes)))" }
            .joined(separator: "\n")
    }
}

/// The Day's Projects as coloured segments, each as wide as its share of the tracked time.
private struct ProjectShareBar: View {
    let projects: [ProjectGroup]

    var body: some View {
        let shares = projects.filter { $0.share > 0 }
        GeometryReader { geometry in
            let available = geometry.size.width - CGFloat(max(shares.count - 1, 0))
            HStack(spacing: 1) {
                ForEach(shares) { share in
                    Rectangle().fill(Color.project(share.project))
                        .frame(width: max(available * share.share, 0))
                }
            }
        }
        .frame(height: 8)
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}
