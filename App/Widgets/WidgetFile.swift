import Foundation
import TimetrackCore

/// The file through which the app tells the widgets what to show (docs/adr/0010). It has a folder of its own outside both
/// containers: the only one that the app may write and the widget extension may read (entitlements in `project.yml`).
enum WidgetFile {
    /// From the user's real home folder; the usual functions give the container of the sandboxed process instead.
    static var url: URL? {
        guard let home = getpwuid(getuid())?.pointee.pw_dir else { return nil }
        return URL(filePath: String(cString: home), directoryHint: .isDirectory)
            .appending(path: "Library/Application Support/Timetrack Widgets/widgets.json")
    }

    /// `nil` when the app has not written it yet, or in a format of another version.
    static func read(from url: URL? = url) -> WidgetSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func write(_ snapshot: WidgetSnapshot, to url: URL? = url) throws {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
    }
}
