import Foundation
import TimetrackCore

/// The file through which the app tells the widgets what to show (docs/adr/0010). It has a folder of its own outside both
/// containers: the only one that the app may write and the widget extension may read (entitlements in `project.yml`). Other
/// users of the Mac may do neither.
enum WidgetFile {
    /// From the user's real home folder; the usual functions give the container of the sandboxed process instead.
    static var url: URL? {
        guard let home = getpwuid(getuid())?.pointee.pw_dir else { return nil }
        return URL(filePath: String(cString: home), directoryHint: .isDirectory)
            .appending(path: "Library/Application Support/Timetrack Widgets/widgets.json")
    }

    /// Far more than the app ever writes, which is usually below one kilobyte.
    static let maximumBytes = 1024 * 1024

    /// `nil` when the app has not written it yet, or in a format of another version, and for one that the app cannot have written.
    static func read(from url: URL? = url) -> WidgetSnapshot? {
        guard let url, let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: maximumBytes + 1), data.count <= maximumBytes,
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data), snapshot.isPlausible else { return nil }
        return snapshot
    }

    static func write(_ snapshot: WidgetSnapshot, to url: URL? = url) throws {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Set each time, since earlier versions created both readable for all. The folder first: it protects a new file until
        // that has its own.
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path(percentEncoded: false))
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path(percentEncoded: false))
    }
}
