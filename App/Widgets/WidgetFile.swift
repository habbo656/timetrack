import Foundation
import TimetrackCore

/// The file through which the app tells the widgets what to show (docs/adr/0010). It has a folder of its own: the widget
/// extension may read that folder and nothing else (entitlement in `project.yml`), so not the store next to it.
enum WidgetFile {
    /// From the user's real home folder; in the sandboxed extension, the usual functions give its container instead.
    private static var url: URL? {
        guard let home = getpwuid(getuid())?.pointee.pw_dir else { return nil }
        return URL(filePath: String(cString: home), directoryHint: .isDirectory)
            .appending(path: "Library/Application Support/Timetrack/Widgets/widgets.json")
    }

    /// `nil` when the app has not written it yet, or in a format of another version.
    static func read() -> WidgetSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func write(_ snapshot: WidgetSnapshot) throws {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
    }
}
