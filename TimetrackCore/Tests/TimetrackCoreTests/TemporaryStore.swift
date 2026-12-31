import Foundation

/// Removes a test's store with SQLite's files beside it.
func removeStore(at url: URL) {
    for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path(percentEncoded: false) + suffix) }
}
