import SwiftUI
import TimetrackCore

/// Periods of Days Off as bars across a row of Days, like all-day events in Outlook. Lies over the Days; clicks
/// beside the bars reach them.
struct DaysOffBars: View {
    static let barHeight: CGFloat = 18
    static let laneSpacing: CGFloat = 2

    let bars: [DaysOffBar]
    let columnCount: Int
    /// Between two columns.
    var columnSpacing: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            let columnWidth = (geometry.size.width - columnSpacing * CGFloat(columnCount - 1)) / CGFloat(max(columnCount, 1))
            // Lower where the row has no space for all lanes, so that no period is hidden.
            let laneHeight = (geometry.size.height + Self.laneSpacing) / CGFloat(max(Self.laneCount(bars), 1))
            let height = min(Self.barHeight, max(laneHeight - Self.laneSpacing, 3))
            ForEach(bars) { bar in
                DaysOffBarView(bar: bar)
                    .frame(width: max(CGFloat(bar.columns.count) * (columnWidth + columnSpacing) - columnSpacing - 4, 0),
                           height: height)
                    .offset(x: CGFloat(bar.columns.lowerBound) * (columnWidth + columnSpacing) + 2,
                            y: CGFloat(bar.lane) * (height + Self.laneSpacing))
            }
        }
    }

    static func laneCount(_ bars: [DaysOffBar]) -> Int {
        (bars.map(\.lane).max() ?? -1) + 1
    }

    /// The height of `lanes` full bars.
    static func height(lanes: Int) -> CGFloat {
        CGFloat(lanes) * (barHeight + laneSpacing) - laneSpacing
    }
}

private struct DaysOffBarView: View {
    let bar: DaysOffBar
    @Environment(ReportEditing.self) private var editing

    private var title: String { bar.period.first == bar.period.last ? String(localized: "Day Off") : String(localized: "Days Off") }

    var body: some View {
        let isSelected = editing.selection == .daysOff(bar.period.id)
        let shape = UnevenRoundedRectangle(topLeadingRadius: bar.continuesBefore ? 0 : 4, bottomLeadingRadius: bar.continuesBefore ? 0 : 4,
                                           bottomTrailingRadius: bar.continuesAfter ? 0 : 4, topTrailingRadius: bar.continuesAfter ? 0 : 4)
        HStack(spacing: 4) {
            if bar.continuesBefore { Image(systemName: "chevron.left").imageScale(.small) }
            Text(verbatim: title).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if bar.continuesAfter { Image(systemName: "chevron.right").imageScale(.small) }
        }
        .font(.caption)
        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.gray.opacity(0.35)), in: shape)
        // Hides the lines between the Days.
        .background(.background, in: shape)
        .clipShape(shape)
        .contentShape(Rectangle())
        .calendarClicks(pressOpens: true) {
            editing.select(.daysOff(bar.period.id))
        } doubleClick: {
            editing.editDaysOff(bar.period)
        } menu: {
            Button("Edit…") { editing.editDaysOff(bar.period) }
            Button("Delete", role: .destructive) { editing.deleteDaysOff(bar.period.id) }
        }
        .help(Text(verbatim: Format.period(first: bar.period.first, last: bar.period.last)))
        .accessibilityLabel(Text(verbatim: "\(title), \(Format.period(first: bar.period.first, last: bar.period.last))"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Offers a new Day Off, for a Day's header, its place in the strip and its cell in the Month.
struct NewDayOffButton: View {
    let day: Date
    @Environment(ReportEditing.self) private var editing

    var body: some View {
        Button("New Day Off…") { editing.newDayOff(on: day) }
    }
}
