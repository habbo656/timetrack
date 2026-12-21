import Foundation
import Observation
import TimetrackMockData

/// The Report's editing actions: opens the editors and applies what needs no dialog.
@MainActor
@Observable
final class ReportEditing {
    let store: PrototypeStore
    /// The editor shown as a sheet.
    var sheet: ReportEditorModel?
    /// The create popup, shown at its place in the Timeline.
    var creating: ReportEditorModel?
    /// The Time Entry waiting for the user to confirm its deletion.
    var deleting: MockTimeEntry?

    init(store: PrototypeStore) { self.store = store }

    func open(_ kind: ReportEditorModel.Kind) {
        guard store.requestEdit() else { return }
        let model = ReportEditorModel(kind: kind, store: store) { [weak self] in
            self?.sheet = nil
            self?.creating = nil
        }
        if case .create = kind { creating = model } else { sheet = model }
    }

    /// `false` where time is already tracked or in the future.
    func create(at moment: Date) -> Bool {
        guard let interval = store.data.defaultInterval(at: moment, now: LaunchOptions.now) else { return false }
        open(.create(interval))
        return true
    }

    func merge(_ entry: MockTimeEntry, with neighbour: MockTimeEntry) {
        guard store.requestEdit() else { return }
        store.data = store.data.mergingTimeEntry(entry.id, with: neighbour.id)
    }

    func delete(_ entry: MockTimeEntry) {
        guard store.requestEdit() else { return }
        store.data = store.data.deletingTimeEntry(entry.id)
    }

    func saveSummary(_ text: String, day: Date, project: MockProject?) {
        store.data = store.data.settingProjectSummary(day: day, projectID: project?.id, text: text)
    }
}

/// State of one open editor. Refused edits show a notice and change nothing.
@MainActor
@Observable
final class ReportEditorModel: Identifiable {
    enum Kind {
        case edit(MockTimeEntry)
        case create(DateInterval)
        case split(MockTimeEntry)
        case reassign(MockTimeEntry)
        /// Changes the Activity for all its Time Entries.
        case changeActivity(MockActivity)
    }

    let kind: Kind
    private let store: PrototypeStore
    let close: () -> Void
    /// The Project the Activity already has: stays valid as `@Name` when archived.
    private let currentProjectID: MockProject.ID?

    /// Input line syntax: description with optional `@Name`.
    var text = ""
    var start: Date { didSet { error = nil } }
    var end: Date { didSet { error = nil } }
    var splitTime: Date { didSet { error = nil } }
    private var error: TimeEntryEditError?
    /// Set while the user is asked whether to merge with an existing Activity.
    var collision: ActivityCollision?

    init(kind: Kind, store: PrototypeStore, close: @escaping () -> Void) {
        self.kind = kind
        self.store = store
        self.close = close
        let now = LaunchOptions.now
        var activity: MockActivity?
        switch kind {
        case let .edit(entry), let .split(entry), let .reassign(entry):
            start = entry.start
            end = entry.end ?? now
            splitTime = store.data.defaultSplit(of: entry, now: now)
            activity = store.data.activity(entry.activityID)
        case let .create(interval):
            start = interval.start
            end = interval.end
            splitTime = interval.start
        case let .changeActivity(existing):
            start = now
            end = now
            splitTime = now
            activity = existing
        }
        currentProjectID = activity?.projectID
        text = activity.map(store.data.inputText(for:)) ?? ""
    }

    var isRunning: Bool {
        if case let .edit(entry) = kind { entry.isRunning } else { false }
    }

    var showsTimes: Bool {
        switch kind {
        case .edit, .create: true
        default: false
        }
    }

    var isSplit: Bool {
        if case .split = kind { true } else { false }
    }

    private var input: Result<ActivityInput, InputLineError> {
        store.data.parseActivity(text, keeping: currentProjectID)
    }

    var canApply: Bool { isSplit || (try? input.get()) != nil }

    /// Why the edit was refused, or what is wrong with the typed Activity.
    var notice: String? {
        if let error { return notice(for: error) }
        if !isSplit, case let .failure(error) = input { return error.notice }
        return nil
    }

    private func notice(for error: TimeEntryEditError) -> String {
        switch error {
        case let .overlaps(entry):
            let name = store.data.activity(entry.activityID)?.description ?? ""
            let day = entry.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            let end = Format.end(entry.end)
            return String(localized: "Overlaps with “\(name)” (\(day), \(Format.time(entry.start))–\(end)).",
                          comment: "Notice naming the conflicting Time Entry: Activity, day, start and end")
        case .endNotAfterStart:
            return String(localized: "The end must be after the start.", comment: "Notice for a Time Entry")
        case .inFuture:
            return String(localized: "Time Entries cannot be in the future.", comment: "Notice for a Time Entry")
        case .splitOutside:
            return String(localized: "The split time must be between start and end.", comment: "Notice when splitting a Time Entry")
        }
    }

    func apply(merging: Bool = false) {
        guard store.requestEdit() else { return }
        let now = LaunchOptions.now
        if case let .split(entry) = kind {
            return finish(store.data.splittingTimeEntry(entry.id, at: splitTime, now: now))
        }
        guard case let .success(input) = input else { return }
        switch kind {
        case .split: break
        case let .edit(entry):
            // Opened on a running Time Entry, the editor never sets its end, even if tracking stopped meanwhile.
            finish(store.data.changingTimeEntry(entry.id, start: start, end: isRunning ? nil : end, now: now)
                .map { $0.reassigningTimeEntry(entry.id, description: input.description, projectID: input.projectID) })
        case .create:
            finish(store.data.addingTimeEntry(
                description: input.description, projectID: input.projectID, start: start, end: end, now: now))
        case let .reassign(entry):
            finish(.success(store.data.reassigningTimeEntry(entry.id, description: input.description, projectID: input.projectID)))
        case let .changeActivity(activity):
            switch store.data.changingActivity(activity.id, description: input.description, projectID: input.projectID, merging: merging) {
            case let .success(data): finish(.success(data))
            case let .failure(collision): self.collision = collision
            }
        }
    }

    private func finish(_ result: Result<MockDataSet, TimeEntryEditError>) {
        switch result {
        case let .success(data):
            store.data = data
            close()
        case let .failure(error):
            self.error = error
        }
    }
}
