import AppKit
import Observation
import TimetrackCore

/// The Report's editing actions: opens the editors and applies what needs no dialog.
@MainActor
@Observable
final class ReportEditing {
    let store: AppStore
    /// The editor shown as a sheet.
    var sheet: ReportEditorModel?
    /// The create popup, shown at its place in the Timeline.
    var creating: ReportEditorModel? {
        didSet { store.newEntry = creating }
    }
    /// The preview of filling gaps, shown as a sheet.
    var fillingGaps: GapFillRequest?
    /// The Planned Entry or event being taken over, with the preview as a sheet.
    var takingOver: PlannedItem?
    /// The one to take over once the editor's sheet has closed: only one sheet can be open.
    @ObservationIgnored private var takingOverNext: PlannedEntryValue.ID?
    /// The edited Project Summary waiting for the user to confirm that it is replaced.
    var regenerating: SummaryPlace?
    /// The Days Off dialog, shown as a sheet.
    var daysOffEdit: DaysOffEdit?
    /// What a click in the calendar selected.
    private(set) var selection: Selection?
    /// Counts the clicks that select: each moves the keyboard focus to the calendar, for the Delete key.
    private(set) var selectionClicks = 0

    /// What the last click on a Day or Time Entry in the calendar shows in the list beside it.
    private(set) var reveal: Reveal?

    /// Where the selected Days were first clicked; Shift-click and dragging extend from there.
    @ObservationIgnored private var firstSelectedDay: Date?

    enum Selection: Equatable {
        /// Consecutive Days, by their starts.
        case days(ClosedRange<Date>)
        case daysOff(DaysOffPeriod.ID)
        /// A Time Entry's part on one Day, by the Day's start.
        case timeEntry(TimeEntryValue.ID, day: Date)
        case planned(PlannedEntryValue.ID)
        case event(CalendarEvent.ID)
    }

    struct Reveal: Equatable {
        /// The Day's start.
        let day: Date
        /// The card of the clicked Time Entry's Project; `nil` for a click on the Day.
        let card: ProjectGroup.ID?
        /// Tells two clicks on the same item apart.
        let number: Int
    }

    /// Where a Project Summary belongs.
    struct SummaryPlace {
        let day: Date
        /// `nil`: No Project.
        let project: ProjectValue?
    }

    init(store: AppStore) { self.store = store }

    func open(_ kind: ReportEditorModel.Kind) {
        guard store.requestEdit() else { return }
        let model = ReportEditorModel(kind: kind, store: store) { [weak self] in
            self?.sheet = nil
            self?.creating = nil
        } takeOver: { [weak self] in
            self?.takingOverNext = $0
        }
        if case .create = kind { creating = model } else { sheet = model }
    }

    /// `false` where time is already tracked. In the future, it offers a Planned Entry.
    func create(at moment: Date) -> Bool {
        let book = store.projectBook
        guard let interval = book.defaultInterval(at: moment) ?? book.defaultPlannedInterval(at: moment) else { return false }
        open(.create(interval))
        return true
    }

    /// Stores the times a drag in the Timeline ended with. The running Time Entry gets only a new start.
    func changeTimes(of entry: TimeEntryValue, to interval: DateInterval) {
        guard interval.start != entry.start || (!entry.isRunning && interval.end != entry.end) else { return }
        let calendar = store.data.calendar
        edit(entry.id, undoName: String(localized: "Edit Time Entry")) { book, stored in
            try book.changeTimes(of: stored, start: interval.start, end: entry.isRunning ? nil : interval.end, calendar: calendar)
        }
    }

    func merge(_ entry: TimeEntryValue, with neighbourID: TimeEntryValue.ID) {
        edit(entry.id, undoName: String(localized: "Merge Time Entries", comment: "Undo menu item's action")) { book, entry in
            guard let neighbour = book.timeEntry(neighbourID) else { return }
            try book.merge(entry, with: neighbour)
        }
    }

    /// Deletes the Time Entry's part on this Day. Without confirmation: ⌘Z takes it back.
    func delete(_ id: TimeEntryValue.ID, on day: Date) {
        let calendar = store.data.calendar
        edit(id, undoName: String(localized: "Delete Time Entry", comment: "Undo menu item's action")) { book, entry in
            try book.delete(entry, on: day, calendar: calendar)
        }
    }

    /// Deletes the Activity's Time Entries on this Day, without confirmation as well.
    func delete(_ activity: ActivityValue, on day: Date) {
        guard store.requestEdit(), let stored = store.projectBook.activity(activity.id) else { return }
        let calendar = store.data.calendar
        applyEdit(undoName: String(localized: "Delete Time Entries", comment: "Undo menu item's action")) { book in
            try book.delete(stored, on: day, calendar: calendar)
        }
    }

    // MARK: Planned Entries

    func changeTimes(of plan: PlannedEntryValue, to interval: DateInterval) {
        guard interval != plan.interval, store.requestEdit() else { return }
        let calendar = store.data.calendar
        applyEdit(undoName: String(localized: "Edit Planned Entry")) { book in
            try book.changeTimes(ofPlannedEntry: plan.id, start: interval.start, end: interval.end, calendar: calendar)
        }
    }

    /// Without confirmation: ⌘Z takes it back.
    func deletePlanned(_ id: PlannedEntryValue.ID) {
        guard store.requestEdit() else { return }
        applyEdit(undoName: String(localized: "Delete Planned Entry", comment: "Undo menu item's action")) { try $0.deletePlannedEntry(id) }
    }

    /// Shows what taking it over changes. Nothing happens before its start.
    func beginTakingOver(_ id: PlannedEntryValue.ID) {
        guard store.requestEdit(), let plan = store.projectBook.plannedEntry(id), store.projectBook.canTakeOver(plan) else { return }
        takingOver = .planned(plan)
    }

    /// The editor's sheet has closed.
    func sheetClosed() {
        guard let next = takingOverNext else { return }
        takingOverNext = nil
        beginTakingOver(next)
    }

    func takeOver(_ item: PlannedItem, projectID: ProjectValue.ID?) {
        guard store.requestEdit() else { return }
        let isSaved = store.attempt {
            try store.editHistory(undoName: item.takeOverTitle) { book in
                let project = projectID.flatMap(book.project)
                switch item {
                case let .planned(plan): try book.takeOverPlannedEntry(plan.id, project: project)
                case let .event(event): try book.takeOver(event, project: project)
                }
            }
        }
        if isSaved { takingOver = nil }
    }

    // MARK: Calendar Events

    /// As for a Planned Entry; what a double-click does, since an event cannot be edited here.
    func beginTakingOver(_ event: CalendarEvent) {
        guard store.requestEdit() else { return }
        guard store.projectBook.canTakeOver(event) else { return NSSound.beep() }
        takingOver = .event(event)
    }

    /// Without confirmation: ⌘Z takes it back. The calendar itself never changes.
    func hide(_ event: CalendarEvent) {
        guard store.requestEdit() else { return }
        applyEdit(undoName: String(localized: "Hide Event", comment: "Undo menu item's action")) { try $0.hide(event) }
    }

    // MARK: Selection

    func select(_ selection: Selection) {
        self.selection = selection
        selectionClicks += 1
    }

    func deselect() { selection = nil }

    func isSelected(_ day: Date) -> Bool { selectedDays?.contains(day) ?? false }

    private var selectedDays: ClosedRange<Date>? {
        if case let .days(days) = selection { days } else { nil }
    }

    /// Selects this Day; with the Shift key also the Days between it and the one selected before.
    func clickDay(_ day: Date) {
        let extends = selectedDays != nil && NSApp.currentEvent?.modifierFlags.contains(.shift) == true
        selectDays(from: extends ? firstSelectedDay ?? day : day, to: day)
        reveal(day: day)
    }

    /// Selects the Time Entry's part on its Day.
    func click(_ segment: EntrySegment) {
        select(segment.selection)
        reveal(day: segment.day, card: .init(day: segment.day, projectID: segment.activity.projectID))
    }

    private func reveal(day: Date, card: ProjectGroup.ID? = nil) {
        reveal = Reveal(day: day, card: card, number: (reveal?.number ?? 0) + 1)
    }

    func selectDays(from first: Date, to last: Date) {
        firstSelectedDay = first
        let days = Selection.days(min(first, last)...max(first, last))
        if selection != days { select(days) }
    }

    // MARK: Days Off

    /// For all selected Days when `day` is one of them.
    func newDayOff(on day: Date) {
        guard store.requestEdit() else { return }
        let days = selectedDays.flatMap { $0.contains(day) ? $0 : nil } ?? day...day
        daysOffEdit = DaysOffEdit(periodID: nil, first: days.lowerBound, last: days.upperBound)
    }

    /// What the Return key does: edits the selected Time Entry, Planned Entry or Days Off, takes over an event, enters a Day Off on the selected Days.
    /// `false` without a selection.
    func openSelection() -> Bool {
        switch selection {
        case let .days(days): newDayOff(on: days.lowerBound)
        case let .timeEntry(id, _):
            guard let entry = store.projectBook.timeEntry(id).flatMap(TimeEntryValue.init) else { return false }
            open(.edit(entry))
        case let .daysOff(id):
            guard let period = store.projectBook.daysOff(calendar: store.data.calendar).first(where: { $0.id == id }) else { return false }
            editDaysOff(period)
        case let .planned(id):
            guard let plan = store.projectBook.plannedEntry(id) else { return false }
            open(.editPlanned(plan))
        case let .event(id):
            guard let event = store.projectBook.calendarEvent(id) else { return false }
            beginTakingOver(event)
        case nil: return false
        }
        return true
    }

    func editDaysOff(_ period: DaysOffPeriod) {
        guard store.requestEdit() else { return }
        daysOffEdit = DaysOffEdit(periodID: period.id, first: period.first, last: period.last)
    }

    /// Closes the dialog when it was saved; returns the notice why the Days Off were refused.
    func save(_ edit: DaysOffEdit, first: Date, last: Date) -> String? {
        guard store.requestEdit() else { return nil }
        let calendar = store.data.calendar
        var refusal: String?
        let undoName = edit.periodID == nil ? String(localized: "New Day Off") : String(localized: "Edit Days Off")
        let isSaved = store.editWorkingHours(undoName: undoName) { book in
            do {
                if let id = edit.periodID {
                    try book.changeDaysOff(id, from: first, to: last, calendar: calendar)
                } else {
                    try book.addDaysOff(from: first, to: last, calendar: calendar)
                }
            } catch let DaysOffError.tooEarly(earliest) {
                refusal = Format.tooEarlyNotice(earliest: earliest)
            }
        }
        if isSaved, refusal == nil { daysOffEdit = nil }
        return refusal
    }

    /// Without confirmation: ⌘Z takes it back.
    func deleteDaysOff(_ id: DaysOffPeriod.ID) {
        guard store.requestEdit() else { return }
        let isSaved = store.editWorkingHours(undoName: String(localized: "Delete Days Off", comment: "Undo menu item's action")) {
            try $0.removeDaysOff(id)
        }
        if isSaved, selection == .daysOff(id) { deselect() }
    }

    /// What the Delete key does; `nil` without a selected period, Time Entry, Planned Entry or event.
    var deleteSelection: (() -> Void)? {
        switch selection {
        case let .daysOff(id): { self.deleteDaysOff(id) }
        case let .timeEntry(id, day): { self.delete(id, on: day) }
        case let .planned(id): { self.deletePlanned(id) }
        case let .event(id): { if let event = self.store.projectBook.calendarEvent(id) { self.hide(event) } }
        case .days, nil: nil
        }
    }

    func previewGaps(days: [Date]) {
        guard store.requestEdit() else { return }
        fillingGaps = GapFillRequest(days: days)
    }

    func fillGaps(_ request: GapFillRequest) {
        guard store.requestEdit() else { return }
        let isSaved = store.attempt { try store.fillGaps(days: request.days) }
        if isSaved { fillingGaps = nil }
    }

    /// The menu and drag & drop offer only edits the core accepts, so a failure means that saving failed or that tracking
    /// changed during a drag.
    private func edit(_ id: TimeEntryValue.ID, undoName: String, _ change: (ProjectBook, TimeEntry) throws -> Void) {
        guard store.requestEdit(), let stored = store.projectBook.timeEntry(id) else { return }
        applyEdit(undoName: undoName) { book in try change(book, stored) }
    }

    private func applyEdit(undoName: String, _ change: (ProjectBook) throws -> Void) {
        do {
            try store.editHistory(undoName: undoName, change)
        } catch let error as TimeEntryEditError {
            NSLog("Timetrack: edit refused: \(error)")
            NSSound.beep()
        } catch {
            store.attempt { throw error }
        }
    }

    /// Creates the Project Summary (`nil`: there is none yet) or generates it again; asks first when that replaces the
    /// user's own text.
    func regenerateSummary(_ summary: ProjectSummary?, at place: SummaryPlace) {
        if summary?.isEdited == true { regenerating = place } else { regenerate(place) }
    }

    func regenerate(_ place: SummaryPlace) {
        store.regenerateSummary(day: place.day, projectID: place.project?.id)
    }
}

/// State of one open editor. Refused edits show a notice and change nothing.
@MainActor
@Observable
final class ReportEditorModel: Identifiable {
    enum Kind {
        case edit(TimeEntryValue)
        /// A Time Entry, or a Planned Entry when it ends in the future.
        case create(DateInterval)
        case editPlanned(PlannedEntryValue)
        case split(TimeEntryValue)
        /// Changes the Activity for all its Time Entries.
        case changeActivity(ActivityValue)
    }

    let kind: Kind
    private let store: AppStore
    let close: () -> Void
    private let takeOver: (PlannedEntryValue.ID) -> Void
    /// The Project the Activity already has: stays valid as `@Name` when archived.
    private let currentProjectID: ProjectValue.ID?

    /// Whether the popup for a new entry is open. macOS closes it when the user turns to another window.
    private(set) var isPopupOpen = true
    /// Asks the user whether to discard the typed Activity; replaced by tests.
    @ObservationIgnored var confirmsDiscarding = UnsavedChanges.confirmsDiscarding

    /// Input line syntax: description with optional `@Name`.
    var text = "" {
        // A text field also writes back unchanged text, which must not hide the notice.
        didSet { if text != oldValue { refusal = nil } }
    }
    var start: Date { didSet { refusal = nil } }
    var end: Date {
        didSet {
            refusal = nil
            if case .create = kind { isPlanned = end > LaunchOptions.now }
        }
    }
    /// Whether this creates or edits a Planned Entry. Kept as shown when the end passes while the editor is open.
    private(set) var isPlanned: Bool
    var splitTime: Date { didSet { refusal = nil } }
    let completion = ProjectCompletion()
    /// Why the last attempt to apply the edit failed.
    private var refusal: String?
    /// Set while the user is asked whether to merge with an existing Activity.
    var collision: ActivityCollision?

    /// `takeOver` is called before `close` when the Planned Entry is to be taken over next.
    init(kind: Kind, store: AppStore, close: @escaping () -> Void, takeOver: @escaping (PlannedEntryValue.ID) -> Void = { _ in }) {
        self.kind = kind
        self.store = store
        self.close = close
        self.takeOver = takeOver
        let now = LaunchOptions.now, book = store.projectBook
        var activity: Activity?, isPlanned = false, plan: PlannedEntryValue?
        switch kind {
        case let .edit(entry), let .split(entry):
            start = entry.start
            end = entry.end ?? now
            let stored = book.timeEntry(entry.id)
            splitTime = stored.map(book.defaultSplit) ?? entry.start
            activity = stored?.activity
        case let .create(interval):
            start = interval.start
            end = interval.end
            splitTime = interval.start
            isPlanned = interval.isPlanned
        case let .editPlanned(existing):
            start = existing.start
            end = existing.end
            splitTime = existing.start
            isPlanned = true
            plan = existing
        case let .changeActivity(existing):
            start = now
            end = now
            splitTime = now
            activity = book.activity(existing.id)
        }
        self.isPlanned = isPlanned
        if let plan {
            let project = plan.projectID.flatMap(book.project)
            currentProjectID = project?.id
            text = book.inputText(plan.description, project: project)
        } else {
            currentProjectID = activity?.project?.id
            text = activity.map(book.inputText) ?? ""
        }
    }

    /// The Projects to complete; read live, like everything about the history.
    var data: ProjectDirectory { store.data }

    var isRunning: Bool {
        if case let .edit(entry) = kind { entry.isRunning } else { false }
    }

    var showsTimes: Bool {
        switch kind {
        case .edit, .create, .editPlanned: true
        default: false
        }
    }

    /// Where the date pickers begin: earlier only when the editor was opened there, so that they show the actual date.
    var earliestDate: Date {
        let earliest = store.data.calendar.earliestSelectableDay
        return switch kind {
        case let .edit(entry), let .split(entry): min(earliest, entry.start)
        case let .create(interval): min(earliest, interval.start)
        case let .editPlanned(plan): min(earliest, plan.start)
        case .changeActivity: earliest
        }
    }

    var isSplit: Bool {
        if case .split = kind { true } else { false }
    }

    /// A time taken over from a neighbouring Time Entry, and that one's Activity.
    struct NeighbourTime {
        let time: Date
        let activity: String
    }

    /// The end of the previous Time Entry on the Day, for the start.
    var previousEnd: NeighbourTime? {
        guard let previous = neighbours.previous, let end = previous.end else { return nil }
        return NeighbourTime(time: end, activity: store.activityDescription(previous.activityID))
    }

    /// The start of the next Time Entry on the Day, for the end.
    var nextStart: NeighbourTime? {
        guard !isRunning, let next = neighbours.next else { return nil }
        return NeighbourTime(time: next.start, activity: store.activityDescription(next.activityID))
    }

    /// Those of the Time Entry as stored or offered, not of the times typed here.
    private var neighbours: (previous: TimeEntryValue?, next: TimeEntryValue?) {
        switch kind {
        case let .edit(entry): store.nearestTimeEntries(to: entry.id)
        case let .create(interval): store.nearestTimeEntries(to: interval)
        case let .editPlanned(plan): store.nearestTimeEntries(to: plan.interval)
        case .split, .changeActivity: (nil, nil)
        }
    }

    /// `false` also when the start is there already: the button would do nothing.
    var canSetStartToPrevious: Bool { previousEnd.map { $0.time != start } ?? false }
    var canSetEndToNext: Bool { nextStart.map { $0.time != end } ?? false }

    func setStartToPrevious() {
        if let previousEnd { start = previousEnd.time }
    }

    func setEndToNext() {
        if let nextStart { end = nextStart.time }
    }

    // MARK: Closing the popup for a new entry

    /// Whether closing the popup would lose a typed Activity. Changed times alone do not count.
    var hasUnsavedText: Bool {
        guard case .create = kind else { return false }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Asks before a typed Activity is lost; `false` keeps the popup open, with everything as typed.
    func mayDiscard() -> Bool {
        guard hasUnsavedText else { return true }
        let question = isPlanned
            ? String(localized: "Discard the new Planned Entry?", comment: "Question before the popup for a new entry closes")
            : String(localized: "Discard the new Time Entry?", comment: "Question before the popup for a new entry closes")
        let info = String(localized: "“\(text)” has not been saved.", comment: "Explains the question; the value is the Activity as typed")
        guard !confirmsDiscarding(question, info) else { return true }
        // The question itself has closed it.
        reopenPopup()
        return false
    }

    /// macOS closed the popup: after Esc, which cancels, or because the user turned to another window or app. Then a typed
    /// Activity waits for `reopenPopup`. Clicks in the Report do not get here with one (`ReportWindow`).
    func popupClosed(byEsc: Bool) {
        isPopupOpen = false
        if byEsc || !hasUnsavedText { close() }
    }

    func reopenPopup() { isPopupOpen = true }

    private var input: Result<ParsedActivity, InputLineRejection> {
        store.parseActivity(text, keeping: currentProjectID)
    }

    var canApply: Bool { isSplit || (try? input.get()) != nil }

    /// Why the edit was refused, or what is wrong with the typed Activity.
    var notice: String? {
        if let refusal { return refusal }
        if !isSplit, case let .failure(error) = input { return completion.notice(for: error) }
        return nil
    }

    /// Only an existing Planned Entry that has started.
    var canTakeOver: Bool {
        if case .editPlanned = kind { start <= LaunchOptions.now } else { false }
    }

    /// Stores what was typed first, as an edit of its own.
    func applyAndTakeOver() {
        guard case let .editPlanned(plan) = kind else { return }
        if save(merging: false) {
            takeOver(plan.id)
            close()
        }
    }

    func apply(merging: Bool = false) {
        if save(merging: merging) { close() }
    }

    /// Returns whether it was saved; otherwise the editor stays open.
    private func save(merging: Bool) -> Bool {
        guard store.requestEdit() else { return false }
        refusal = nil
        do {
            try store.editHistory(undoName: undoName(merging: merging)) { book in try apply(to: book, merging: merging) }
            return true
        } catch TimeEntryEditError.tooLong where isPlanned {
            refusal = String(localized: "A Planned Entry cannot be longer than 24 hours.", comment: "Notice for a Planned Entry")
        } catch let error as TimeEntryEditError {
            refusal = error.notice
        } catch let collision as ActivityCollision {
            self.collision = collision
        } catch let error as MissingError {
            refusal = error.notice
        } catch is InputLineRejection {
            // `notice` names what is wrong with the typed Activity.
        } catch {
            NSLog("Timetrack: cannot store the edit: \(error)")
            refusal = String(localized: "The change could not be saved.")
        }
        return false
    }

    /// The Edit menu's name for this edit, the editor's title.
    private func undoName(merging: Bool) -> String {
        switch kind {
        case .edit: String(localized: "Edit Time Entry")
        case .create: isPlanned ? String(localized: "New Planned Entry") : String(localized: "New Time Entry")
        case .editPlanned: String(localized: "Edit Planned Entry")
        case .split: String(localized: "Split Time Entry")
        case .changeActivity:
            merging ? String(localized: "Merge Activities", comment: "Undo menu item's action") : String(localized: "Edit Activity")
        }
    }

    /// Throws whenever nothing is changed: returning closes the editor.
    private func apply(to book: ProjectBook, merging: Bool) throws {
        if case let .split(entry) = kind {
            guard let entry = book.timeEntry(entry.id) else { throw MissingError.timeEntry }
            try book.split(entry, at: splitTime)
            return
        }
        let calendar = store.data.calendar
        // Fails when the typed Project was renamed or archived since the editor allowed applying.
        let input = try input.get()
        switch kind {
        case .split: break
        case let .edit(entry):
            guard let entry = book.timeEntry(entry.id) else { throw MissingError.timeEntry }
            // Opened on a running Time Entry, the editor never sets its end, even if tracking stopped meanwhile.
            try book.update(entry, start: start, end: isRunning ? nil : end, description: input.description, project: input.project,
                            calendar: calendar)
        case .create where isPlanned:
            try book.createPlannedEntry(input.description, project: input.project, start: start, end: end, calendar: calendar)
        case let .editPlanned(plan):
            guard book.plannedEntry(plan.id) != nil else { throw MissingError.plannedEntry }
            try book.updatePlannedEntry(plan.id, description: input.description, project: input.project, start: start, end: end,
                                        calendar: calendar)
        case .create:
            try book.createTimeEntry(input.description, project: input.project, start: start, end: end, calendar: calendar)
        case let .changeActivity(activity):
            guard let activity = book.activity(activity.id) else { throw MissingError.activity }
            try book.update(activity, description: input.description, project: input.project, merging: merging)
        }
    }
}

/// What the editor was opened for disappeared while it was open.
private enum MissingError: Error {
    case timeEntry, plannedEntry, activity

    var notice: String {
        switch self {
        case .timeEntry: String(localized: "This Time Entry no longer exists.", comment: "Notice in an editor")
        case .plannedEntry: String(localized: "This Planned Entry no longer exists.", comment: "Notice in an editor")
        case .activity: String(localized: "This Activity no longer exists.", comment: "Notice in an editor")
        }
    }
}

private extension TimeEntryEditError {
    /// The editor's notice for this refusal.
    var notice: String {
        switch self {
        case let .overlaps(entry):
            let name = entry.activityDescription
            let day = entry.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            let end = Format.end(entry.end)
            return String(localized: "Overlaps with “\(name)” (\(day), \(Format.time(entry.start))–\(end)).",
                          comment: "Notice naming the conflicting Time Entry: Activity, day, start and end")
        case .endNotAfterStart:
            return String(localized: "The end must be after the start.", comment: "Notice for a Time Entry")
        case .inFuture:
            return String(localized: "Time Entries cannot be in the future.", comment: "Notice for a Time Entry")
        case let .tooEarly(earliest):
            return Format.tooEarlyNotice(earliest: earliest)
        case .tooLong:
            return String(localized: "A Time Entry cannot be longer than 24 hours.", comment: "Notice for a Time Entry")
        case .endOfRunning:
            return String(localized: "The end of a running Time Entry cannot be changed.", comment: "Notice for a Time Entry")
        case .splitOutside:
            return String(localized: "The split time must be between start and end.", comment: "Notice when splitting a Time Entry")
        case .notAdjacent:
            return String(localized: "Only adjacent Time Entries can be merged.", comment: "Notice when merging Time Entries")
        }
    }
}
