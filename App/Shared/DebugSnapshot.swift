import AppKit
import SwiftUI

/// Renders a view into a PNG from inside the process (no screen-recording permission needed) and quits.
/// Triggered by `--snapshot`, see `LaunchOptions`.
enum DebugSnapshot {
    /// For a window, pass its frame view (the content view's superview) so the window background is drawn too.
    @MainActor
    static func capture(_ view: NSView?, to path: String) {
        guard let view else {
            FileHandle.standardError.write(Data("snapshot: no view\n".utf8))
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

    /// Shows a SwiftUI view in a window of its own (e.g. a menu's custom item, which cannot be
    /// captured inside the open menu) and returns the window's frame view.
    @MainActor
    static func host(_ content: some View) -> NSView? {
        let window = NSWindow(contentViewController: NSHostingController(rootView: content.background(.background)))
        window.styleMask = [.borderless]
        window.makeKeyAndOrderFront(nil)
        return window.contentView?.superview
    }
}
