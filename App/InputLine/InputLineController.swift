import AppKit
import KeyboardShortcuts
import SwiftUI
import TimetrackMockData

extension KeyboardShortcuts.Name {
    /// Opens the input line from any app.
    static let openInputLine = Self("openInputLine", default: .init(.space, modifiers: [.control, .option]))
    /// Stops tracking from any app; not set by default.
    static let stopTracking = Self("stopTracking")
}

/// Shows the input line as a floating, centred, non-activating panel above all apps, full-screen ones
/// included. Esc, a click outside or submitting closes it.
@MainActor
final class InputLineController: NSObject, NSWindowDelegate {
    private let data: () -> MockDataSet
    private let parse: (String) -> Result<InputLineCommand, InputLineError>
    private let suggest: (String) -> [InputLineModel.Suggestion]
    private let running: () -> InputLineModel.Running?
    private let submit: (InputLineCommand) -> Void
    private lazy var panel = InputLinePanel(delegate: self)
    private var clickMonitor: Any?
    /// Ordering the panel out resigns its key status, which would close it again.
    private var isClosing = false

    /// `data` (Projects for `@` completion) and `running` are read on every opening; `parse` and `suggest`
    /// read the real Projects and Activities; `submit` receives the command after the panel closed.
    init(data: @escaping () -> MockDataSet, parse: @escaping (String) -> Result<InputLineCommand, InputLineError>,
         suggest: @escaping (String) -> [InputLineModel.Suggestion], running: @escaping () -> InputLineModel.Running?, submit: @escaping (InputLineCommand) -> Void) {
        self.data = data
        self.parse = parse
        self.suggest = suggest
        self.running = running
        self.submit = submit
    }

    func toggle() {
        if panel.isVisible { close() } else { show() }
    }

    @discardableResult
    func show(text: String = "") -> NSPanel {
        let model = InputLineModel(
            data: data(), running: running(), text: text, parse: parse, suggest: suggest,
            submit: { [unowned self] command in
                close()
                submit(command)
            },
            close: { [unowned self] in close() })
        let hosting = NSHostingController(rootView: InputLineView(model: model))
        hosting.sizingOptions = .preferredContentSize
        panel.contentViewController = hosting

        // Like Spotlight: horizontally centred, upper third, on the screen with the mouse pointer;
        // the top edge stays put while the suggestion list grows and shrinks.
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let size = hosting.view.fittingSize
            let top = visible.maxY - visible.height * 0.2
            panel.anchorTop = top
            panel.setFrame(NSRect(x: visible.midX - size.width / 2, y: top - size.height, width: size.width, height: size.height), display: true)
        }
        panel.makeKeyAndOrderFront(nil)

        clickMonitor = clickMonitor ?? NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        return panel
    }

    func close() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        guard panel.isVisible, !isClosing else { return }
        isClosing = true
        defer { isClosing = false }
        panel.orderOut(nil)
        panel.contentViewController = nil
    }

    // A click into another window of this app (e.g. the Report) takes the key status away.
    func windowDidResignKey(_ notification: Notification) {
        close()
    }
}

private final class InputLinePanel: NSPanel {
    /// When set, every frame change keeps the top edge at this y.
    var anchorTop: CGFloat?

    init(delegate: NSWindowDelegate) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: true)
        self.delegate = delegate
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        var rect = frameRect
        if let anchorTop { rect.origin.y = anchorTop - rect.height }
        super.setFrame(rect, display: flag)
        invalidateShadow()
    }
}
