import Foundation
import TimetrackCore
import WidgetKit

/// Keeps the widgets current: writes their file on every change and every minute (a sign that the app runs), and
/// reloads them only when the content changed, since macOS limits reloads.
@MainActor
final class WidgetUpdater {
    private let snapshot: () -> WidgetSnapshot
    private let writeFile: (WidgetSnapshot) throws -> Void
    private let reload: () -> Void
    /// What the widgets were last reloaded for.
    private var shown: WidgetSnapshot?

    /// Tests replace `writeFile` and `reload`, which reach the user's widgets.
    init(writeFile: @escaping (WidgetSnapshot) throws -> Void = { try WidgetFile.write($0) },
         reload: @escaping () -> Void = { WidgetCenter.shared.reloadAllTimelines() },
         snapshot: @escaping () -> WidgetSnapshot) {
        self.writeFile = writeFile
        self.reload = reload
        self.snapshot = snapshot
    }

    func update() {
        write(snapshot())
    }

    /// The app quits: tracking counts as stopped now, as the next launch will find.
    func updateForQuitting() {
        let snapshot = snapshot()
        write(snapshot.stopped(at: snapshot.writtenAt, calendar: .timetrack))
    }

    private func write(_ snapshot: WidgetSnapshot) {
        do {
            try writeFile(snapshot)
        } catch {
            NSLog("Timetrack: cannot write the widgets' file: \(error)")
            return
        }
        guard shown?.hasSameContent(as: snapshot) != true else { return }
        shown = snapshot
        reload()
    }
}
