import SwiftUI
import TimetrackMockData

struct ReportView: View {
    let model: ReportPrototypeModel

    @State private var period: ReportPeriod
    @State private var anchor: Date
    /// Mock setting; the real one lives in Settings (#13).
    @AppStorage("prototype.showWeekend") private var showWeekend = true

    init(model: ReportPrototypeModel) {
        self.model = model
        _anchor = State(initialValue: model.openedAt)
        _period = State(initialValue: LaunchOptions.reportPeriod ?? .week)
    }

    private var days: [Date] { model.days(period: period, anchor: anchor, showWeekend: showWeekend) }
    private var periodDays: [Date] { model.days(period: period, anchor: anchor, showWeekend: true) }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            HSplitView {
                Group {
                    if period == .month {
                        ReportMonthGrid(model: model, weeks: model.monthWeeks(anchor: anchor, showWeekend: showWeekend)) { day in
                            anchor = day
                            period = .day
                        }
                    } else {
                        ReportTimeline(model: model, days: days)
                    }
                }
                .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)

                ReportSidePanel(model: model, days: days.map(model.dayGroup(for:)),
                                periodDays: periodDays.map(model.dayGroup(for:)))
                    .frame(minWidth: 340, idealWidth: 400, maxWidth: 560, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 900, minHeight: 560)
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Picker("Period", selection: $period) {
                ForEach(ReportPeriod.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            HStack(spacing: 2) {
                Button { anchor = model.shifted(anchor, period: period, by: -1) } label: {
                    Image(systemName: "chevron.left")
                }
                .help("Previous")
                Button("Today") { anchor = model.openedAt }
                Button { anchor = model.shifted(anchor, period: period, by: 1) } label: {
                    Image(systemName: "chevron.right")
                }
                .help("Next")
            }

            Text(title).font(.title3.weight(.semibold))
            Spacer()
            if period != .day {
                Toggle("Show weekend", isOn: $showWeekend).toggleStyle(.checkbox)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var title: String {
        let calendar = model.calendar
        switch period {
        case .day:
            return anchor.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        case .week:
            let interval = calendar.dateInterval(of: .weekOfYear, for: anchor)!
            let last = calendar.date(byAdding: .day, value: 6, to: interval.start)!
            let week = calendar.component(.weekOfYear, from: anchor)
            let first = interval.start.formatted(.dateTime.day().month(.abbreviated))
            let lastDay = last.formatted(.dateTime.day().month(.abbreviated).year())
            return String(localized: "Week \(week) · \(first) – \(lastDay)", comment: "Report title: week number and date range")
        case .month:
            return anchor.formatted(.dateTime.month(.wide).year())
        }
    }
}
