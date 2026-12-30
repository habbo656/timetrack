import Foundation
import SwiftData

/// A Planned Entry as stored (docs/adr/0015). No Time Entry, so nothing that counts tracked time sees it.
@Model
final class StoredPlannedEntry {
    @Attribute(.unique) private(set) var id: UUID
    var descriptionText: String
    /// `nil`: No Project.
    var projectID: UUID?
    var start: Date
    var end: Date

    init(id: UUID, descriptionText: String, projectID: UUID?, start: Date, end: Date) {
        self.id = id
        self.descriptionText = descriptionText
        self.projectID = projectID
        self.start = start
        self.end = end
    }
}

/// A Planned Entry (GLOSSARY.md): time the user intends to spend, which they may take over into the tracked time.
public struct PlannedEntryValue: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let description: String
    /// `nil`: No Project.
    public let projectID: ProjectValue.ID?
    public let start: Date
    public let end: Date

    public var interval: DateInterval { DateInterval(start: start, end: end) }

    public init(id: UUID, description: String, projectID: ProjectValue.ID?, start: Date, end: Date) {
        self.id = id
        self.description = description
        self.projectID = projectID
        self.start = start
        self.end = end
    }

    init(_ entry: StoredPlannedEntry) {
        id = entry.id
        description = entry.descriptionText
        projectID = entry.projectID
        start = entry.start
        end = entry.end
    }
}

/// Planned Entries (ticket #1). They may lie anywhere, also over each other and over Time Entries. Times are cut to the
/// minute; refused ones throw `TimeEntryEditError` and change nothing.
extension ProjectBook {
    /// Those with time between the two moments, by start, longer ones first.
    public func plannedEntries(from start: Date, to end: Date) -> [PlannedEntryValue] {
        fetch(FetchDescriptor<StoredPlannedEntry>(predicate: #Predicate { $0.start < end && $0.end > start })).map(PlannedEntryValue.init)
            .sorted { ($0.start, $1.end, $0.id.uuidString) < ($1.start, $0.end, $1.id.uuidString) }
    }

    public func plannedEntry(_ id: UUID) -> PlannedEntryValue? {
        storedPlannedEntry(id).map(PlannedEntryValue.init)
    }

    @discardableResult
    public func createPlannedEntry(_ description: String, project: Project?, start: Date, end: Date, calendar: Calendar) throws -> PlannedEntryValue {
        let (start, end) = try checkedPlan(from: start, to: end, calendar: calendar)
        let entry = StoredPlannedEntry(id: UUID(), descriptionText: description, projectID: project?.id, start: start, end: end)
        context.insert(entry)
        try save()
        return PlannedEntryValue(entry)
    }

    /// Does nothing when it is gone, like the ones below.
    public func updatePlannedEntry(_ id: UUID, description: String, project: Project?, start: Date, end: Date, calendar: Calendar) throws {
        guard let entry = storedPlannedEntry(id) else { return }
        (entry.start, entry.end) = try checkedPlan(from: start, to: end, calendar: calendar)
        entry.descriptionText = description
        entry.projectID = project?.id
        try save()
    }

    public func changeTimes(ofPlannedEntry id: UUID, start: Date, end: Date, calendar: Calendar) throws {
        guard let entry = storedPlannedEntry(id) else { return }
        (entry.start, entry.end) = try checkedPlan(from: start, to: end, calendar: calendar)
        try save()
    }

    /// All of it, also when it spans midnight.
    public func deletePlannedEntry(_ id: UUID) throws {
        guard let entry = storedPlannedEntry(id) else { return }
        context.delete(entry)
        try save()
    }

    // MARK: Internals

    var storedPlannedEntries: [StoredPlannedEntry] { fetch(FetchDescriptor<StoredPlannedEntry>()) }

    func storedPlannedEntry(_ id: UUID) -> StoredPlannedEntry? {
        fetch(FetchDescriptor<StoredPlannedEntry>(predicate: #Predicate { $0.id == id })).first
    }

    /// A deleted Project's Planned Entries stay, without a Project. Does not save.
    func removeFromPlannedEntries(_ project: Project) {
        for entry in storedPlannedEntries where entry.projectID == project.id { entry.projectID = nil }
    }

    /// The same limits as for the Time Entry it may become.
    private func checkedPlan(from start: Date, to end: Date, calendar: Calendar) throws -> (Date, Date) {
        let start = Self.minute(of: start), end = Self.minute(of: end)
        guard start < end else { throw TimeEntryEditError.endNotAfterStart }
        guard start >= calendar.earliestSelectableDay else { throw TimeEntryEditError.tooEarly(earliest: calendar.earliestSelectableDay) }
        guard end.timeIntervalSince(start) <= Self.maximumDuration else { throw TimeEntryEditError.tooLong }
        return (start, end)
    }
}

/// Where drag & drop and a double-click in the Timeline put Planned Entries: as for Time Entries (TimeEntryDragging.swift),
/// but others and the current time are no limits. Nothing is changed here.
extension ProjectBook {
    /// The one offered at `moment`: 30 minutes from the quarter hour before it. `nil` when it would have ended.
    public func defaultPlannedInterval(at moment: Date) -> DateInterval? {
        let interval = DateInterval(start: Self.step(ofMinutes: 15, before: moment), duration: 30 * 60)
        return interval.end > currentMinute ? interval : nil
    }

    /// The range for one dragged from `anchor` to `moment` on the anchor's Day, in either direction. `nil` when it ends by
    /// now: that is a Time Entry.
    public func newPlannedInterval(from anchor: Date, to moment: Date, calendar: Calendar) -> DateInterval? {
        let day = calendar.startOfDay(for: anchor), dayEnd = calendar.nextDay(after: day)
        guard day >= calendar.earliestSelectableDay else { return nil }
        let first = Self.nearestQuarter(to: anchor, orOneOf: []), second = Self.nearestQuarter(to: moment, orOneOf: [])
        var start = max(min(first, second), day), end = min(max(first, second), dayEnd)
        if end.timeIntervalSince(start) < Self.shortestDrag {
            end = min(start.addingTimeInterval(Self.shortestDrag), dayEnd)
            start = end.addingTimeInterval(-Self.shortestDrag)
        }
        // The Day on which the clocks go back is longer.
        if end.timeIntervalSince(start) > Self.maximumDuration { end = start.addingTimeInterval(Self.maximumDuration) }
        return end > currentMinute ? DateInterval(start: start, end: end) : nil
    }

    /// Its times when `edge` is dragged to `moment`.
    public func resized(_ plan: PlannedEntryValue, _ edge: TimeEntryEdge, to moment: Date, calendar: Calendar) -> DateInterval {
        let shortest = min(Self.shortestDrag, plan.interval.duration)
        switch edge {
        case .start:
            let earliest = max(plan.end.addingTimeInterval(-Self.maximumDuration), min(calendar.earliestSelectableDay, plan.start))
            let start = Self.nearestQuarter(to: moment, orOneOf: [plan.start])
            return DateInterval(start: min(max(start, earliest), plan.end.addingTimeInterval(-shortest)), end: plan.end)
        case .end:
            let end = Self.nearestQuarter(to: moment, orOneOf: [plan.end])
            return DateInterval(start: plan.start, end: max(min(end, plan.start.addingTimeInterval(Self.maximumDuration)),
                                                            plan.start.addingTimeInterval(shortest)))
        }
    }

    /// Not one spanning midnight, like a Time Entry.
    public func canMove(_ plan: PlannedEntryValue, calendar: Calendar) -> Bool {
        plan.end <= calendar.nextDay(after: calendar.startOfDay(for: plan.start))
    }

    /// Its times when its start is dragged to `moment` on the Day containing `day`, within that Day.
    public func moved(_ plan: PlannedEntryValue, toStart moment: Date, on day: Date, calendar: Calendar) -> DateInterval {
        let duration = plan.interval.duration
        let dayStart = max(calendar.startOfDay(for: day), calendar.earliestSelectableDay)
        let latest = calendar.nextDay(after: dayStart).addingTimeInterval(-duration)
        let start = Self.nearestQuarter(to: moment, orOneOf: [plan.start])
        return DateInterval(start: max(min(start, latest), dayStart), duration: duration)
    }

    private static func nearestQuarter(to moment: Date, orOneOf others: [Date]) -> Date {
        let quarter = step(ofMinutes: 15, before: moment)
        return (others + [quarter, quarter.addingTimeInterval(15 * 60)])
            .min { abs($0.timeIntervalSince(moment)) < abs($1.timeIntervalSince(moment)) } ?? moment
    }
}
