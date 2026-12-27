import Foundation
import TimetrackCore
import TimetrackMockData
import WidgetKit

/// Keeps the widgets current: writes their file on every change and every minute (a sign that the app runs), and
/// reloads them only when the content changed, since macOS limits reloads.
@MainActor
final class WidgetUpdater {
    private let snapshot: () -> WidgetSnapshot
    /// What the widgets were last reloaded for.
    private var shown: WidgetSnapshot?

    init(snapshot: @escaping () -> WidgetSnapshot) {
        self.snapshot = snapshot
    }

    func update() {
        write(snapshot())
    }

    /// The app quits: tracking counts as stopped now, as the next launch will find.
    func updateForQuitting() {
        let snapshot = snapshot()
        write(snapshot.stopped(at: snapshot.writtenAt, calendar: MockData.calendar))
    }

    private func write(_ snapshot: WidgetSnapshot) {
        do {
            try WidgetFile.write(snapshot)
        } catch {
            NSLog("Timetrack: cannot write the widgets' file: \(error)")
            return
        }
        guard shown?.hasSameContent(as: snapshot) != true else { return }
        shown = snapshot
        WidgetCenter.shared.reloadAllTimelines()
    }
}
