import SwiftUI
import TimetrackMockData

/// Month grid, Monday first: each Day shows its tracked time and a bar with the coloured Project shares; the Days Off
/// lie across the cells.
struct ReportMonthGrid: View {
    let model: ReportPrototypeModel
    let weeks: [[Date?]]
    /// The month's Days by their start, from one core query.
    let groups: [Date: DayGroup]
    /// Opens the Day whose number is clicked.
    let openDay: (Date) -> Void

    private let spacing: CGFloat = 6
    @Environment(ReportEditing.self) private var editing
    @State private var gridSize = CGSize.zero

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            VStack(spacing: spacing) {
                ForEach(weeks.indices, id: \.self) { index in
                    HStack(spacing: spacing) {
                        ForEach(Array(weeks[index].enumerated()), id: \.offset) { _, day in
                            if let day, let group = groups[model.calendar.startOfDay(for: day)] {
                                MonthDayCell(
                                    group: group,
                                    isToday: model.calendar.isDate(day, inSameDayAs: model.openedAt),
                                    open: { openDay(group.day) })
                                    .selectsDaysByDragging(from: group.day, rows: weeks, size: gridSize, editing: editing)
                            } else {
                                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                    }
                    .overlay { daysOff(in: weeks[index]) }
                }
            }
            .coordinateSpace(.named(daysCoordinateSpace))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { gridSize = $0 }
            .padding(8)
        }
    }

    private func daysOff(in week: [Date?]) -> some View {
        let bars = model.daysOffBars(on: week)
        // Most Days Off have no tracked time; then the bars can use its space, which a low window needs.
        let coversTrackedTime = bars.contains { bar in
            week[bar.columns].contains { day in
                day.flatMap { groups[model.calendar.startOfDay(for: $0)] }.map { !$0.projects.isEmpty } ?? false
            }
        }
        return DaysOffBars(bars: bars, columnCount: week.count, columnSpacing: spacing)
            .padding(.top, MonthDayCell.numberHeight)
            .padding(.bottom, coversTrackedTime ? MonthDayCell.trackedTimeHeight : 4)
    }

    private var header: some View {
        // Any row names the weekdays of its columns; take each column's first real Day.
        let columns = weeks.first?.indices.map { column in weeks.lazy.compactMap { $0[column] }.first } ?? []
        return HStack(spacing: spacing) {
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
    /// The space the cell needs above and below the Days Off.
    static let numberHeight: CGFloat = 26
    static let trackedTimeHeight: CGFloat = 40

    let group: DayGroup
    let isToday: Bool
    let open: () -> Void
    @Environment(ReportEditing.self) private var editing
    @State private var isHovered = false
    @State private var isNumberHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Spacer(minLength: 0)
            if !group.projects.isEmpty {
                Text(verbatim: Format.duration(minutes: group.trackedMinutes))
                    .font(.title3.monospacedDigit().weight(.semibold))
                ProjectShareBar(projects: group.projects)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(background, in: RoundedRectangle(cornerRadius: 6))
        .overlay {
            if isToday { RoundedRectangle(cornerRadius: 6).strokeBorder(.tint, lineWidth: 1.5) }
        }
        .contentShape(Rectangle())
        .calendarClicks {
            editing.clickDay(group.day)
        } doubleClick: {
            editing.newDayOff(on: group.day)
        } menu: {
            NewDayOffButton(day: group.day)
        }
        .overlay(alignment: .topLeading) { number }
        .onHover { isHovered = $0 }
        .help(Text(verbatim: tooltip))
    }

    /// A button of its own over the cell's.
    private var number: some View {
        Button(action: open) {
            Text(verbatim: group.day.formatted(.dateTime.day()))
                .fontWeight(isToday ? .bold : .regular)
                .foregroundStyle(isToday ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .underline(isNumberHovered)
                .padding(8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isNumberHovered = $0 }
        .contextMenu { NewDayOffButton(day: group.day) }
        .help("Show Day")
    }

    private var background: AnyShapeStyle {
        if editing.isSelected(group.day) { return AnyShapeStyle(Color.accentColor.opacity(0.25)) }
        return isHovered ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.background.secondary)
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
