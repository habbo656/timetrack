import AppKit
import SwiftUI

/// Renders a view into a PNG from inside the process (no screen-recording permission needed) and quits.
/// Triggered by `--snapshot`, see `LaunchOptions`.
enum DebugSnapshot {
    /// `path` is `-` for the standard output. For a window, pass its frame view (the content view's superview) so the window background is drawn too.
    @MainActor
    static func capture(_ view: NSView?, to path: String) {
        guard let view else {
            FileHandle.standardError.write(Data("snapshot: no view\n".utf8))
            exit(1)
        }
        view.layoutSubtreeIfNeeded()
        guard let bitmap = bitmapWithLists(of: view), let png = bitmap.representation(using: .png, properties: [:]) else { exit(1) }
        do {
            if path == "-" {
                try FileHandle.standardOutput.write(contentsOf: png)
            } else {
                try png.write(to: URL(fileURLWithPath: path))
            }
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("snapshot: \(error)\n".utf8))
            exit(1)
        }
    }

    /// The view and, over it, the lists its window shows in windows of their own (`ProjectTextField`), which may be larger.
    @MainActor
    private static func bitmapWithLists(of view: NSView) -> NSBitmapImageRep? {
        guard let bitmap = bitmap(of: view) else { return nil }
        guard let window = view.window, let lists = window.childWindows?.filter({ $0 is ProjectListPanel }), !lists.isEmpty else { return bitmap }
        let frame = window.convertToScreen(view.convert(view.bounds, to: nil))
        let all = lists.reduce(frame) { $0.union($1.frame) }
        let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
        guard let result = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(all.width * scale), pixelsHigh: Int(all.height * scale), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        result.size = all.size
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: result)
        bitmap.draw(in: frame.offsetBy(dx: -all.minX, dy: -all.minY))
        for list in lists {
            guard let content = list.contentView, let bitmap = Self.bitmap(of: content) else { continue }
            bitmap.draw(in: list.frame.offsetBy(dx: -all.minX, dy: -all.minY), from: .zero, operation: .sourceOver, fraction: 1,
                        respectFlipped: false, hints: nil)
        }
        return result
    }

    @MainActor
    private static func bitmap(of view: NSView) -> NSBitmapImageRep? {
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        if let bitmap { view.cacheDisplay(in: view.bounds, to: bitmap) }
        return bitmap
    }

    /// Types `--type-text` at the end of the window's completing text field and waits for the list.
    @MainActor
    static func typeText(in window: NSWindow?) async {
        guard let text = LaunchOptions.typeText, let window, let content = window.contentView,
              let field = completingField(in: content), window.makeFirstResponder(field), let editor = field.currentEditor()
        else { return }
        editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0)
        editor.insertText(text)
        try? await Task.sleep(for: .seconds(0.5))
    }

    @MainActor
    private static func completingField(in view: NSView) -> CompletingTextField? {
        view as? CompletingTextField ?? view.subviews.lazy.compactMap { completingField(in: $0) }.first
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
