import AppKit

/// Renders a window into a PNG from inside the process (no screen-recording permission needed) and quits.
/// Triggered by `--snapshot`, see `LaunchOptions`.
enum DebugSnapshot {
    @MainActor
    static func capture(_ window: NSWindow?, to path: String) {
        // The frame view (content view's superview) draws the window background as well.
        guard let view = window?.contentView?.superview else {
            FileHandle.standardError.write(Data("snapshot: no window\n".utf8))
            exit(1)
        }
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { exit(1) }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("snapshot: \(error)\n".utf8))
            exit(1)
        }
    }
}
