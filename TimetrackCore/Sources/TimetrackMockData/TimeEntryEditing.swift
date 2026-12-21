import Foundation

// Editing in the Report on mock data, for the Phase 1 prototype (ticket #12).
// Phase 2 replaces it with TimetrackCore's Time Entry and Activity commands.

/// Why a Time Entry edit is refused.
public enum TimeEntryEditError: Error, Equatable, Sendable {
    /// Carries the conflicting Time Entry.
    case overlaps(MockTimeEntry)
    case endNotAfterStart
    case inFuture
    /// The split time is not strictly between start and end.
    case splitOutside
}

/// A changed Activity would equal this existing one; merging them needs the user's confirmation.
public struct ActivityCollision: Error, Equatable, Sendable {
    public let existing: MockActivity

    public init(existing: MockActivity) { self.existing = existing }
}

/// A typed Activity: description with optional `@Name`.
public struct ActivityInput: Equatable, Sendable {
    public let description: String
    public let projectID: MockProject.ID?

    public init(description: String, projectID: MockProject.ID?) {
        self.description = description
        self.projectID = projectID
    }
}

extension MockDataSet {
    /// Changes start and end. A running Time Entry keeps running: its `end` is ignored.
    /// `end: nil` keeps the current end.
    public func changingTimeEntry(_ id: MockTimeEntry.ID, start: Date, end: Date?, now: Date) -> Result<MockDataSet, TimeEntryEditError> {
        guard let index = timeEntries.firstIndex(where: { $0.id == id }) else { return .success(self) }
        var entry = timeEntries[index]
        entry.start = start
        if !entry.isRunning, let end { entry.end = end }
        if let error = editError(for: entry, now: now) { return .failure(error) }
        var copy = self
        copy.timeEntries[index] = entry
        return .success(copy)
    }

    /// Adds a Time Entry; an existing description and Project combination is reused.
    public func addingTimeEntry(description: String, projectID: MockProject.ID?, start: Date, end: Date, now: Date) -> Result<MockDataSet, TimeEntryEditError> {
        var copy = self
        let entry = MockTimeEntry(
            id: UUID(), activityID: copy.findOrAddActivity(description: description, projectID: projectID), start: start, end: end)
        if let error = editError(for: entry, now: now) { return .failure(error) }
        copy.timeEntries.append(entry)
        return .success(copy)
    }

    /// The interval offered for a new Time Entry at `moment`: 30 minutes from the 5-minute step before it,
    /// shortened to fit between the neighbouring Time Entries and `now`. `nil` where time is already
    /// tracked and in the future.
    public func defaultInterval(at moment: Date, now: Date) -> DateInterval? {
        let isTracked = timeEntries.contains { $0.start <= moment && moment < ($0.end ?? now) }
        guard moment < now, !isTracked else { return nil }
        let previousEnd = timeEntries.map { $0.end ?? now }.filter { $0 <= moment }.max() ?? .distantPast
        let nextStart = timeEntries.map(\.start).filter { $0 > moment }.min() ?? .distantFuture
        let start = max(step(before: moment, minutes: 5), previousEnd)
        return DateInterval(start: start, end: min(start.addingTimeInterval(30 * 60), nextStart, now))
    }

    /// The middle of a Time Entry, on a 5-minute step when one lies inside, otherwise on a full minute.
    public func defaultSplit(of entry: MockTimeEntry, now: Date) -> Date {
        let middle = entry.start.addingTimeInterval((entry.end ?? now).timeIntervalSince(entry.start) / 2)
        let fiveMinutes = step(before: middle, minutes: 5)
        return fiveMinutes > entry.start ? fiveMinutes : step(before: middle, minutes: 1)
    }

    private func step(before moment: Date, minutes: Int) -> Date {
        let day = calendar.startOfDay(for: moment), seconds = Double(minutes * 60)
        return day.addingTimeInterval((moment.timeIntervalSince(day) / seconds).rounded(.down) * seconds)
    }

    /// Splits a Time Entry in two of the same Activity; the second part of a running one keeps running.
    public func splittingTimeEntry(_ id: MockTimeEntry.ID, at moment: Date, now: Date) -> Result<MockDataSet, TimeEntryEditError> {
        guard let index = timeEntries.firstIndex(where: { $0.id == id }) else { return .success(self) }
        let entry = timeEntries[index]
        guard entry.start < moment, moment < entry.end ?? now else { return .failure(.splitOutside) }
        var copy = self
        copy.timeEntries[index].end = moment
        copy.timeEntries.insert(MockTimeEntry(id: UUID(), activityID: entry.activityID, start: moment, end: entry.end), at: index + 1)
        return .success(copy)
    }

    /// The Time Entries ending exactly where this one starts and starting exactly where it ends.
    public func adjacentTimeEntries(to id: MockTimeEntry.ID) -> (previous: MockTimeEntry?, next: MockTimeEntry?) {
        guard let entry = timeEntries.first(where: { $0.id == id }) else { return (nil, nil) }
        return (timeEntries.first { $0.end == entry.start && $0.id != id },
                timeEntries.first { $0.start == entry.end && $0.id != id })
    }

    /// Extends a Time Entry over an adjacent one, which disappears; the result keeps the Activity of `id`.
    /// Unchanged when the two are not adjacent.
    public func mergingTimeEntry(_ id: MockTimeEntry.ID, with neighbourID: MockTimeEntry.ID) -> MockDataSet {
        let (previous, next) = adjacentTimeEntries(to: id)
        var copy = self
        guard let index = timeEntries.firstIndex(where: { $0.id == id }) else { return copy }
        if let previous, previous.id == neighbourID {
            copy.timeEntries[index].start = previous.start
        } else if let next, next.id == neighbourID {
            copy.timeEntries[index].end = next.end
        } else {
            return copy
        }
        return copy.deletingTimeEntry(neighbourID)
    }

    /// Moves one Time Entry to the Activity with this description and Project.
    public func reassigningTimeEntry(_ id: MockTimeEntry.ID, description: String, projectID: MockProject.ID?) -> MockDataSet {
        var copy = self
        guard let index = timeEntries.firstIndex(where: { $0.id == id }) else { return copy }
        copy.timeEntries[index].activityID = copy.findOrAddActivity(description: description, projectID: projectID)
        copy.removeActivityIfUnused(timeEntries[index].activityID)
        return copy
    }

    public func deletingTimeEntry(_ id: MockTimeEntry.ID) -> MockDataSet {
        var copy = self
        guard let index = timeEntries.firstIndex(where: { $0.id == id }) else { return copy }
        copy.timeEntries.remove(at: index)
        copy.removeActivityIfUnused(timeEntries[index].activityID)
        return copy
    }

    /// Why `entry` cannot be stored next to the other Time Entries; the running one lasts until `now`.
    private func editError(for entry: MockTimeEntry, now: Date) -> TimeEntryEditError? {
        let end = entry.end ?? now
        guard entry.start <= now, end <= now else { return .inFuture }
        guard entry.start < end || entry.isRunning else { return .endNotAfterStart }
        return timeEntries
            .first { $0.id != entry.id && $0.start < end && ($0.end ?? now) > entry.start }
            .map { .overlaps($0) }
    }

    // MARK: Activities

    /// Renames an Activity or changes its Project, for all its Time Entries. When that makes it equal to
    /// an existing Activity, it fails unless `merging`, which moves its Time Entries to the existing one.
    public func changingActivity(_ id: MockActivity.ID, description: String, projectID: MockProject.ID?, merging: Bool = false) -> Result<MockDataSet, ActivityCollision> {
        var copy = self
        guard let index = activities.firstIndex(where: { $0.id == id }) else { return .success(copy) }
        guard let existing = activities.first(where: { $0.id != id && $0.description == description && $0.projectID == projectID }) else {
            copy.activities[index].description = description
            copy.activities[index].projectID = projectID
            return .success(copy)
        }
        guard merging else { return .failure(ActivityCollision(existing: existing)) }
        for index in copy.timeEntries.indices where copy.timeEntries[index].activityID == id {
            copy.timeEntries[index].activityID = existing.id
        }
        copy.removeActivityIfUnused(id)
        return .success(copy)
    }

    /// Parses an Activity in the input line's syntax; `stop` is no Activity. `keeping` stays valid
    /// as `@Name` although archived, so an Activity on it can be edited.
    public func parseActivity(_ text: String, keeping archivedID: MockProject.ID? = nil) -> Result<ActivityInput, InputLineError> {
        var data = self
        if let index = data.projects.firstIndex(where: { $0.id == archivedID }) { data.projects[index].isArchived = false }
        return data.parseInputLine(text).flatMap { command in
            switch command {
            case let .start(description, projectID): .success(ActivityInput(description: description, projectID: projectID))
            case .stop: .failure(.missingDescription)
            }
        }
    }

    /// The Activity as it would be typed, e.g. "Checkout API @Acme".
    public func inputText(for activity: MockActivity) -> String {
        [activity.description, project(activity.projectID).map { "@\($0.name)" }].compactMap { $0 }.joined(separator: " ")
    }

    // MARK: Project Summaries

    /// Stores a Project Summary written by hand, one bullet per line; an empty text removes it
    /// and an unchanged one keeps it as it is.
    public func settingProjectSummary(day: Date, projectID: MockProject.ID?, text: String) -> MockDataSet {
        let bullets = text.split(separator: "\n")
            .map { line in
                let line = line.trimmingCharacters(in: .whitespaces)
                let marker = ["• ", "- ", "* "].first(where: line.hasPrefix)
                return String(line.dropFirst(marker?.count ?? 0)).trimmingCharacters(in: .whitespaces)
            }
            .filter { !$0.isEmpty }
        var copy = self
        if projectSummaries.contains(where: { $0.day == day && $0.projectID == projectID && $0.bullets == bullets }) { return copy }
        copy.projectSummaries.removeAll { $0.day == day && $0.projectID == projectID }
        if !bullets.isEmpty {
            copy.projectSummaries.append(MockProjectSummary(
                id: UUID(), day: day, projectID: projectID, bullets: bullets, isEdited: true, isOutdated: false))
        }
        return copy
    }

    // MARK: Helpers

    /// The Activity with this description and Project, added when the combination is new.
    mutating func findOrAddActivity(description: String, projectID: MockProject.ID?) -> MockActivity.ID {
        if let existing = activities.first(where: { $0.description == description && $0.projectID == projectID }) {
            return existing.id
        }
        let activity = MockActivity(id: UUID(), description: description, projectID: projectID)
        activities.append(activity)
        return activity.id
    }

    /// An Activity disappears with its last Time Entry.
    mutating func removeActivityIfUnused(_ id: MockActivity.ID) {
        guard !timeEntries.contains(where: { $0.activityID == id }) else { return }
        activities.removeAll { $0.id == id }
    }
}
