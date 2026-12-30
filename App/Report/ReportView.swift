import SwiftUI
import TimetrackCore

struct ReportView: View {
    @Bindable private var store: AppStore
    private let openedAt: Date
    @State private var editing: ReportEditing

    @State private var period: ReportPeriod
    @State private var anchor: Date
    /// Counts the presses of "Today", which centre the Timeline even when today is already shown.
    @State private var centringRequests = 0
    /// The last request for today (`AppStore.todayRequests`) this view has followed.
    @State private var handledTodayRequests: Int
    @FocusState private var isCalendarFocused: Bool

    init(store: AppStore, openedAt: Date) {
        self.store = store
        self.openedAt = openedAt
        _editing = State(initialValue: ReportEditing(store: store))
        _handledTodayRequests = State(initialValue: store.todayRequests)
        _anchor = State(initialValue: LaunchOptions.reportDate ?? openedAt)
        _period = State(initialValue: LaunchOptions.reportPeriod ?? .week)
    }

    /// The running Time Entry's length is as of the opening or the last change, whichever is later.
    private var model: ReportModel {
        ReportModel(data: store.data, book: store.projectBook, historyRevision: store.historyRevision,
                    openedAt: max(openedAt, store.refreshedAt),
                    roundingGridMinutes: store.settings.roundingGridMinutes, showsCalendarEvents: store.settings.showsCalendarEvents)
    }

    private var showWeekend: Bool { store.settings.showsWeekend }

    private var days: [Date] { model.days(period: period, anchor: anchor, showWeekend: showWeekend) }
    private var periodDays: [Date] { model.days(period: period, anchor: anchor, showWeekend: true) }

    var body: some View {
        // Queried once per update.
        let model = model, days = days, report = model.periodReport(days: periodDays)
        VStack(spacing: 0) {
            toolbar
            CalendarNotice(calendar: store.calendarSync)
            Divider()
            HSplitView {
                Group {
                    if period == .month {
                        ReportMonthGrid(model: model, weeks: model.monthWeeks(anchor: anchor, showWeekend: showWeekend),
                                        groups: report.groups) { day in
                            anchor = day
                            period = .day
                        }
                    } else {
                        ReportTimeline(model: model, days: days, groups: report.groups, centringRequests: centringRequests)
                    }
                }
                .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                .onPeriodSwipe(isEnabled: editing.creating == nil, perform: movePeriod)
                .focusable(interactions: .edit)
                .focusEffectDisabled()
                .focused($isCalendarFocused)
                .onDeleteCommand(perform: editing.deleteSelection)
                .onKeyPress(.return) { editing.openSelection() ? .handled : .ignored }
                .onChange(of: editing.selection) { _, selection in
                    // Switching the period shows the selected Days.
                    if case let .days(days) = selection { anchor = days.lowerBound }
                }
                .onChange(of: editing.selectionClicks) { isCalendarFocused = true }
                // The Delete key must not reach what is no longer visible.
                .onChange(of: days) { editing.deselect() }
                // An edit or its undo may have removed the selected item or moved it out of view.
                .onChange(of: store.historyRevision) { deselectIfGone() }
                .onChange(of: store.settings.showsCalendarEvents) { deselectIfGone() }

                ReportSidePanel(model: model, period: period, days: days.compactMap { report.groups[model.calendar.startOfDay(for: $0)] },
                                periodReport: report)
                    .frame(minWidth: 340, idealWidth: 400, maxWidth: 560, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 900, minHeight: 560)
        .environment(editing)
        .sheet(item: $editing.sheet, onDismiss: editing.sheetClosed) { ReportEditorView(model: $0) }
        .sheet(item: $editing.takingOver) { TakeOverView(item: $0, editing: editing) }
        .sheet(item: $editing.fillingGaps) { GapFillView(request: $0, editing: editing) }
        .sheet(item: $editing.daysOffEdit) { DaysOffEditorView(edit: $0, editing: editing) }
        .alert("Replace edited Project Summary?", isPresented: Binding(
            get: { editing.regenerating != nil }, set: { if !$0 { editing.regenerating = nil } }
        ), presenting: editing.regenerating) { place in
            Button("Replace", role: .destructive) { editing.regenerate(place) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Your own text will be lost.")
        }
        // Also initially: a request may arrive before a new window's view is there to see the change.
        .onChange(of: store.todayRequests, initial: true) { _, requests in
            guard requests != handledTodayRequests else { return }
            handledTodayRequests = requests
            // An open editor belongs to the period shown.
            guard editing.sheet == nil, editing.creating == nil, editing.takingOver == nil, editing.fillingGaps == nil,
                  editing.daysOffEdit == nil else { return }
            anchor = LaunchOptions.now
            period = .day
            centringRequests += 1
        }
        .onChange(of: calendarPeriod, initial: true) { store.calendarSync.show(calendarPeriod) }
        .task {
            openLaunchEditor()
            if LaunchOptions.summarize != nil { store.summarize(days: days) }
        }
    }

    /// Drops the selection when its item is no longer shown.
    private func deselectIfGone() {
        let model = model, days = days
        let isVisible = switch editing.selection {
        case let .daysOff(id): model.daysOffBars(on: days).contains { $0.id == id }
        case let .timeEntry(id, day): model.segments(on: day).contains { $0.entry.id == id }
        case .planned, .event: days.contains { model.plans(on: $0).contains { $0.item.selection == editing.selection } }
        case .days, nil: true
        }
        if !isVisible { editing.deselect() }
    }

    /// The time whose Calendar Events are shown; `nil` in the Month, which shows none.
    private var calendarPeriod: DateInterval? {
        guard period != .month, let first = periodDays.first, let last = periodDays.last else { return nil }
        return DateInterval(start: first, end: model.calendar.nextDay(after: last))
    }

    /// `--report-editor` opens an editor for the `report-editor` snapshot.
    private func openLaunchEditor() {
        if LaunchOptions.reportEditor == "fill-gaps" {
            // The demo history has no gaps under the default limit.
            store.settings.gapLimitMinutes = 60
            return editing.previewGaps(days: periodDays)
        }
        let book = store.projectBook
        if LaunchOptions.reportEditor == "day-off" { return editing.newDayOff(on: model.calendar.startOfDay(for: anchor)) }
        if LaunchOptions.reportEditor == "days-off" {
            if let period = book.daysOff(calendar: model.calendar).last { editing.editDaysOff(period) }
            return
        }
        if LaunchOptions.reportEditor == "plan" || LaunchOptions.reportEditor == "take-over" {
            let plans = model.plans(on: openedAt), name = LaunchOptions.inputText
            guard let plan = plans.first(where: { $0.item.title == name }) ?? plans.first else { return }
            switch plan.item {
            case let .planned(entry): return LaunchOptions.reportEditor == "plan" ? editing.open(.editPlanned(entry)) : editing.beginTakingOver(entry.id)
            case let .event(event): return editing.beginTakingOver(event)
            }
        }
        guard let name = LaunchOptions.reportEditor,
              let stored = name == "running" ? book.runningTimeEntry : book.timeEntries.last(where: { $0.end != nil }),
              let entry = TimeEntryValue(stored)
        else { return }
        switch name {
        case "edit", "running": editing.open(.edit(entry))
        case "split": editing.open(.split(entry))
        case "activity": if let activity = stored.activity { editing.open(.changeActivity(ActivityValue(activity))) }
        case "overlap":
            editing.open(.edit(entry))
            // Two minutes before the Time Entry's start, where the demo history has another one.
            editing.sheet?.start = entry.start.addingTimeInterval(-120)
            // Before applying: changing the text clears the refusal.
            if !LaunchOptions.inputText.isEmpty { editing.sheet?.text = LaunchOptions.inputText }
            editing.sheet?.apply()
        case "create": _ = editing.create(at: model.calendar.moments(atClockHours: 12.5, on: model.calendar.startOfDay(for: openedAt))[0])
        default: return
        }
        let editor = editing.sheet ?? editing.creating
        if !LaunchOptions.inputText.isEmpty { editor?.text = LaunchOptions.inputText }
    }

    private func movePeriod(by step: Int) {
        anchor = model.shifted(anchor, period: period, by: step)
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
                Button { movePeriod(by: -1) } label: {
                    Image(systemName: "chevron.left")
                }
                .help("Previous")
                Button("Today") {
                    // The Report may have been open for hours.
                    store.refresh()
                    anchor = model.openedAt
                    centringRequests += 1
                }
                Button { movePeriod(by: 1) } label: {
                    Image(systemName: "chevron.right")
                }
                .help("Next")
            }

            Text(title).font(.title3.weight(.semibold))
            Spacer()
            if period != .month, store.calendarSync.isConnected {
                Toggle("Show calendar events", isOn: $store.settings.showsCalendarEvents).toggleStyle(.checkbox)
            }
            if period != .day {
                Toggle("Show weekend", isOn: $store.settings.showsWeekend).toggleStyle(.checkbox)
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
