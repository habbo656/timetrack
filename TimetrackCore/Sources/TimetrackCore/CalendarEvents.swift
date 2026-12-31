import Foundation
import SwiftData

/// An event of the user's calendar as last read (docs/adr/0016). Never changed here, only replaced by a refresh.
@Model
final class StoredCalendarEvent {
    /// The provider's id.
    @Attribute(.unique) private(set) var eventID: String
    var title: String
    var start: Date
    var end: Date
    var seriesID: String?

    init(_ event: CalendarEvent) {
        eventID = event.id
        title = event.title
        start = event.start
        end = event.end
        seriesID = event.seriesID
    }
}

/// That the user took an event over or hid it, so that it is not offered again. Kept apart from the event, which a refresh
/// replaces; it holds no title, only the provider's ids.
@Model
final class StoredCalendarDecision {
    @Attribute(.unique) private(set) var eventID: String
    var seriesID: String?
    /// The Project chosen when taking it over; `nil`: No Project.
    var projectID: UUID?
    var isHidden: Bool
    var decidedAt: Date

    init(eventID: String, seriesID: String?, projectID: UUID?, isHidden: Bool, decidedAt: Date) {
        self.eventID = eventID
        self.seriesID = seriesID
        self.projectID = projectID
        self.isHidden = isHidden
        self.decidedAt = decidedAt
    }
}

/// A Calendar Event (GLOSSARY.md): one event of the user's calendar, or one occurrence of a recurring one.
public struct CalendarEvent: Identifiable, Hashable, Sendable, PlannedTime {
    /// The same whenever the event is read, and a different one for each occurrence.
    public let id: String
    public let title: String
    public let start: Date
    public let end: Date
    /// The same for all occurrences of a recurring event; `nil` for a single one.
    public let seriesID: String?
    /// Events with one of these are not stored.
    public var isAllDay = false
    public var isCancelled = false
    public var isDeclined = false

    public init(id: String, title: String, start: Date, end: Date, seriesID: String?) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.seriesID = seriesID
    }

    init(_ event: StoredCalendarEvent) {
        self.init(id: event.eventID, title: event.title, start: event.start, end: event.end, seriesID: event.seriesID)
    }
}

/// Calendar Events (ticket #3): the last known ones, which CalendarSync.swift keeps up to date.
extension ProjectBook {
    /// Those with time between the two moments that were neither taken over nor hidden, by start, longer ones first.
    public func calendarEvents(from start: Date, to end: Date) -> [CalendarEvent] {
        let events = storedCalendarEvents(from: start, to: end)
        guard !events.isEmpty else { return [] }
        let ids = events.map(\.eventID)
        let decided = Set(fetch(FetchDescriptor<StoredCalendarDecision>(predicate: #Predicate { ids.contains($0.eventID) })).map(\.eventID))
        return events.filter { !decided.contains($0.eventID) }.map(CalendarEvent.init)
            .sorted { ($0.start, $1.end, $0.id) < ($1.start, $0.end, $1.id) }
    }

    /// `nil` once it is gone, taken over or hidden.
    public func calendarEvent(_ id: CalendarEvent.ID) -> CalendarEvent? {
        guard fetch(FetchDescriptor<StoredCalendarDecision>(predicate: #Predicate { $0.eventID == id })).isEmpty else { return nil }
        return fetch(FetchDescriptor<StoredCalendarEvent>(predicate: #Predicate { $0.eventID == id })).first.map(CalendarEvent.init)
    }

    /// Those a meeting at this time may have been, the best match first: they share at least half of the shorter one's
    /// time, so that joining early or leaving late does not offer the event before or after it.
    public func calendarEvents(during meeting: DateInterval) -> [CalendarEvent] {
        /// The shared part of all the time the two cover.
        func closeness(_ event: CalendarEvent) -> Double {
            let shared = event.interval.intersection(with: meeting)?.duration ?? 0
            return shared / (event.interval.duration + meeting.duration - shared)
        }
        return calendarEvents(from: meeting.start, to: meeting.end)
            .filter { ($0.interval.intersection(with: meeting)?.duration ?? 0) * 2 >= min($0.interval.duration, meeting.duration) }
            .sorted { closeness($0) > closeness($1) }
    }

    /// The Project chosen when an event of the same series was last taken over; `nil` for none and for one archived since.
    public func preselectedProject(for event: CalendarEvent) -> Project? {
        guard let seriesID = event.seriesID else { return nil }
        var latest = FetchDescriptor<StoredCalendarDecision>(predicate: #Predicate { $0.seriesID == seriesID && !$0.isHidden },
                                                             sortBy: [SortDescriptor(\.decidedAt, order: .reverse)])
        latest.fetchLimit = 1
        let project = fetch(latest).first?.projectID.flatMap(project)
        return project?.isArchived == false ? project : nil
    }

    /// Shows this event no longer; others of its series stay.
    public func hide(_ event: CalendarEvent) throws {
        decide(event, project: nil, isHidden: true)
        try save()
    }

    /// Names a meeting (Meetings.swift); with the `event` it was, that counts as taken over.
    public func nameMeeting(_ meeting: TimeEntry, _ description: String, project: Project?, event: CalendarEvent?) throws {
        if let event { decide(event, project: project, isHidden: false) }
        do {
            try update(meeting, start: meeting.start, end: nil, description: description, project: project)
        } catch {
            // Refused before saving.
            context.rollback()
            throw error
        }
    }

    // MARK: Refreshing

    /// Replaces the events known between the two moments, leaving out those that take no time of the user's. Returns
    /// whether anything changed.
    @discardableResult
    func storeCalendarEvents(_ events: [CalendarEvent], from start: Date, to end: Date) throws -> Bool {
        var new: [String: CalendarEvent] = [:]
        for event in events where !event.isAllDay && !event.isCancelled && !event.isDeclined {
            let event = CalendarEvent(id: event.id, title: event.title, start: Self.minute(of: event.start), end: Self.minute(of: event.end),
                                      seriesID: event.seriesID)
            if event.start < event.end { new[event.id] = event }
        }
        // One may have been moved here from outside the period.
        let ids = Array(new.keys)
        let known = Set(storedCalendarEvents(from: start, to: end))
            .union(fetch(FetchDescriptor<StoredCalendarEvent>(predicate: #Predicate { ids.contains($0.eventID) })))
        var hasChanged = false
        for stored in known {
            guard let event = new.removeValue(forKey: stored.eventID) else {
                context.delete(stored)
                hasChanged = true
                continue
            }
            guard event != CalendarEvent(stored) else { continue }
            (stored.title, stored.start, stored.end, stored.seriesID) = (event.title, event.start, event.end, event.seriesID)
            hasChanged = true
        }
        for event in new.values {
            context.insert(StoredCalendarEvent(event))
            hasChanged = true
        }
        if hasChanged { try save() }
        return hasChanged
    }

    /// Does not save.
    func deleteCalendarEvents() {
        for event in fetch(FetchDescriptor<StoredCalendarEvent>()) { context.delete(event) }
    }

    /// Events taken over for a deleted Project or hidden stay so, without the Project. Does not save.
    func removeFromCalendarDecisions(_ project: Project) {
        let id: UUID? = project.id
        for decision in fetch(FetchDescriptor<StoredCalendarDecision>(predicate: #Predicate { $0.projectID == id })) { decision.projectID = nil }
    }

    // MARK: Internals

    var storedCalendarDecisions: [StoredCalendarDecision] { fetch(FetchDescriptor<StoredCalendarDecision>()) }

    private func storedCalendarEvents(from start: Date, to end: Date) -> [StoredCalendarEvent] {
        fetch(FetchDescriptor<StoredCalendarEvent>(predicate: #Predicate { $0.start < end && $0.end > start }))
    }

    /// Does not save.
    func decide(_ event: CalendarEvent, project: Project?, isHidden: Bool) {
        let id = event.id
        if let stored = fetch(FetchDescriptor<StoredCalendarDecision>(predicate: #Predicate { $0.eventID == id })).first {
            (stored.projectID, stored.isHidden, stored.decidedAt) = (project?.id, isHidden, clock())
        } else {
            context.insert(StoredCalendarDecision(eventID: id, seriesID: event.seriesID, projectID: project?.id, isHidden: isHidden,
                                                  decidedAt: clock()))
        }
    }
}
