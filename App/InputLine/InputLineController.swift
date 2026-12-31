import AppKit
import KeyboardShortcuts
import SwiftUI
import TimetrackCore

extension KeyboardShortcuts.Name {
    /// Opens the input line from any app.
    static let openInputLine = Self("openInputLine", default: .init(.space, modifiers: [.control, .option]))
    /// Stops tracking from any app; not set by default.
    static let stopTracking = Self("stopTracking")
}

/// Shows the input line as a floating, centred, non-activating panel above all apps, full-screen ones
/// included. Esc, a click outside or submitting closes it; a question about a meeting stays open on a click outside.
@MainActor
final class InputLineController: NSObject, NSWindowDelegate {
    private let data: () -> ProjectDirectory
    private let parse: (String) -> Result<InputLineCommand, InputLineRejection>
    private let suggest: (String) -> [InputLineModel.Suggestion]
    private let running: () -> InputLineModel.Running?
    private let submit: (InputLineCommand) -> Void
    private lazy var panel = InputLinePanel(delegate: self)
    private var model: InputLineModel?
    /// The text of an input line closed without submitting it. An opening within a few seconds brings it back: a click elsewhere
    /// may be the one that opens it again (on the reminder or a widget), and Esc or the shortcut may have been a mistake.
    private var closedText: (text: String, at: Date)?
    private var clickMonitor: Any?
    /// Questions about meetings, asked one after the other once no input line is open.
    private var questions: [() -> InputLineModel] = []
    /// How many were asked in a row, the open one included.
    private var askedQuestions = 0
    /// Ordering the panel out resigns its key status, which would close it again.
    private var isClosing = false

    /// `data` (Projects for `@` completion) and `running` are read on every opening; `parse` and `suggest`
    /// read the real Projects and Activities; `submit` receives the command after the panel closed.
    init(data: @escaping () -> ProjectDirectory, parse: @escaping (String) -> Result<InputLineCommand, InputLineRejection>,
         suggest: @escaping (String) -> [InputLineModel.Suggestion], running: @escaping () -> InputLineModel.Running?, submit: @escaping (InputLineCommand) -> Void) {
        self.data = data
        self.parse = parse
        self.suggest = suggest
        self.running = running
        self.submit = submit
    }

    func toggle() {
        if panel.isVisible, model?.question == nil { closeKeepingText() } else { show() }
    }

    /// Leaves an input line that is already open as it is, with the text typed so far.
    @discardableResult
    func show(text: String = "") -> NSPanel {
        if panel.isVisible {
            panel.makeKeyAndOrderFront(nil)
            return panel
        }
        var text = text
        if text.isEmpty, let closedText, Date.now.timeIntervalSince(closedText.at) < 5 { text = closedText.text }
        closedText = nil
        let model = InputLineModel(
            data: data(), running: running(), text: text, parse: parse, suggest: suggest,
            submit: { [unowned self] command in
                close()
                submit(command)
            },
            close: { [unowned self] in closeKeepingText() })
        present(model)
        return panel
    }

    /// Asks what a meeting was about. `events` returns those at its time, read when the question is shown. `answer` receives
    /// the description and Project with the event the meeting was, `assign` the interrupted
    /// Activity when the meeting was part of it; Esc and "Later" leave the meeting unnamed.
    @discardableResult
    func ask(_ question: MeetingQuestion, events: @escaping () -> [MeetingEvent] = { [] }, text: String = MeetingQuestion.prefix, parse: @escaping (String) -> Result<InputLineCommand, InputLineRejection>,
             suggest: @escaping (String) -> [InputLineModel.Suggestion], assign: @escaping (ActivityValue.ID) -> Void,
             answer: @escaping (InputLineCommand, CalendarEvent?) -> Void) -> NSPanel {
        questions.append { [unowned self] in
            InputLineModel(
                data: data(), running: nil, question: question, events: events(), text: text, parse: parse, suggest: suggest,
                submit: { [unowned self] command in
                    let event: CalendarEvent? = if case let .start(description, _) = command { model?.event(named: description) } else { nil }
                    close()
                    answer(command, event)
                },
                assign: { [unowned self] activityID in
                    close()
                    assign(activityID)
                },
                close: { [unowned self] in close() })
        }
        askNext()
        return panel
    }

    private func askNext() {
        if !panel.isVisible, !questions.isEmpty {
            askedQuestions += 1
            present(questions.removeFirst()())
        }
        // Another meeting may end while a question is open.
        if model?.question != nil { model?.questionPosition = (askedQuestions, askedQuestions + questions.count) }
    }

    private func present(_ model: InputLineModel) {
        self.model = model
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
            MainActor.assumeIsolated { self?.closeAfterClick() }
        }
    }

    func close() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        guard panel.isVisible, !isClosing else { return }
        isClosing = true
        defer { isClosing = false }
        panel.orderOut(nil)
        panel.contentViewController = nil
        model = nil
        // After the command of the closed line was run.
        if questions.isEmpty { askedQuestions = 0 } else { DispatchQueue.main.async { [weak self] in self?.askNext() } }
    }

    private func closeAfterClick() {
        guard panel.isVisible, !isClosing, model?.question == nil else { return }
        closeKeepingText()
    }

    private func closeKeepingText() {
        let text = model?.text ?? ""
        close()
        closedText = (text, .now)
    }

    // A click into another window of this app (e.g. the Report) takes the key status away.
    func windowDidResignKey(_ notification: Notification) {
        closeAfterClick()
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
