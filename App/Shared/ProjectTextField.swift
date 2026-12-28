import AppKit
import Observation
import SwiftUI
import TimetrackCore

/// The open list of Projects completing an `@` word in a `ProjectTextField`.
@MainActor
@Observable
final class ProjectCompletion {
    /// Empty while the list is closed.
    private(set) var projects: [ProjectValue] = []
    private(set) var selection = 0

    var isOpen: Bool { !projects.isEmpty }
    var selected: ProjectValue? { projects.indices.contains(selection) ? projects[selection] : nil }

    /// Pre-selects the first entry, so Enter or Tab completes right away.
    fileprivate func offer(_ projects: [ProjectValue]) {
        self.projects = projects
        selection = 0
    }

    /// The notice for the typed text; none about an unknown `@Name` that is still being completed.
    func notice(for error: InputLineRejection) -> String? {
        if isOpen, case .unknownProject = error { return nil }
        return error.notice
    }

    fileprivate func close() {
        // Assigning also notifies the views when nothing changes.
        if isOpen { projects = [] }
    }

    fileprivate func moveSelection(by offset: Int) {
        selection = min(max(selection + offset, 0), projects.count - 1)
    }
}

/// A form's text field for `Description @Project` that completes the `@` word at the cursor while typing. The list lies
/// in a window of its own over the form, so it neither resizes the form nor ends at its edge. An `NSTextField` for the
/// same reason as the Input Line's `InputField`.
struct ProjectTextField: NSViewRepresentable {
    @Binding var text: String
    let data: ProjectDirectory
    /// Owned by the form's model, which holds back its notice about an incomplete `@Name` while the list is open.
    let completion: ProjectCompletion
    var focusesOnAppear = false

    func makeNSView(context: Context) -> NSTextField {
        let field = CompletingTextField()
        field.focusesOnAppear = focusesOnAppear
        field.bezelStyle = .roundedBezel
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.placeholderString = String(localized: "Description @Project")
        field.stringValue = text
        field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if !context.environment.isEnabled {
            // SwiftUI has disabled the field, which drops its editor without `controlTextDidEndEditing`. Closed later,
            // as this is a view update.
            Task { [coordinator = context.coordinator] in coordinator.close() }
        }
        if field.stringValue != text { field.stringValue = text }
    }

    static func dismantleNSView(_ field: NSTextField, coordinator: Coordinator) {
        coordinator.close()
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: ProjectTextField
        private var panel: ProjectListPanel?
        private var isCompleting = false

        private var completion: ProjectCompletion { parent.completion }

        init(parent: ProjectTextField) {
            self.parent = parent
            super.init()
            NotificationCenter.default.addObserver(
                self, selector: #selector(selectionDidChange), name: NSTextView.didChangeSelectionNotification, object: nil)
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
            guard !isCompleting else { return }
            guard let editor = field.currentEditor() as? NSTextView, !editor.hasMarkedText(),
                  let cursor = Range(editor.selectedRange(), in: editor.string)?.lowerBound
            else { return close() }
            let projects = parent.data.projectCompletions(for: editor.string, at: cursor)
            if projects.isEmpty { close() } else { open(projects, under: field) }
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            close()
        }

        /// Moving the cursor closes the list. While typing, this comes before `controlTextDidChange`, with the text changed already.
        @objc private func selectionDidChange(_ notification: Notification) {
            guard completion.isOpen, let editor = notification.object as? NSTextView,
                  editor.delegate as? NSTextField === panel?.field, editor.string == parent.text
            else { return }
            close()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard completion.isOpen else { return false }
            switch selector {
            case #selector(NSResponder.moveDown(_:)): completion.moveSelection(by: 1)
            case #selector(NSResponder.moveUp(_:)): completion.moveSelection(by: -1)
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
                if let project = completion.selected { complete(project) }
            case #selector(NSResponder.cancelOperation(_:)): close()
            default: return false
            }
            return true
        }

        private func complete(_ project: ProjectValue) {
            guard let editor = panel?.field.currentEditor() as? NSTextView,
                  let cursor = Range(editor.selectedRange(), in: editor.string)?.lowerBound
            else { return close() }
            let completed = parent.data.completingProject(project, in: editor.string, at: cursor)
            close()
            // Typed into the editor instead of set on the field, so that ⌘Z takes it back.
            isCompleting = true
            defer { isCompleting = false }
            editor.insertText(completed.text, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
            editor.setSelectedRange(NSRange(completed.cursor..<completed.cursor, in: completed.text))
        }

        private func open(_ projects: [ProjectValue], under field: NSTextField) {
            completion.offer(projects)
            if panel == nil {
                panel = ProjectListPanel(field: field, content: ProjectList(completion: completion) { [weak self] in self?.complete($0) })
            }
            panel?.place()
        }

        func close() {
            completion.close()
            panel?.dismiss()
            panel = nil
        }
    }
}

final class CompletingTextField: NSTextField {
    var focusesOnAppear = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard focusesOnAppear, window != nil else { return }
        // A popover sets its first responder itself while it opens; focusing before leaves a second editor in the field,
        // drawn over the first.
        DispatchQueue.main.async { [weak self] in
            guard let self, currentEditor() == nil else { return }
            window?.makeFirstResponder(self)
        }
    }
}

/// Holds the list under its field, as a child of the field's window. Never key: the field keeps the keyboard.
final class ProjectListPanel: NSPanel {
    let field: NSTextField

    fileprivate init(field: NSTextField, content: ProjectList) {
        self.field = field
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        let hosting = ClickThroughHostingView(rootView: content)
        hosting.sizingOptions = []
        contentView = hosting
        guard let window = field.window else { return }
        level = window.level
        window.addChildWindow(self, ordered: .above)
        // The form resizes when its notice comes or goes, also because the list opened.
        for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(place), name: name, object: window)
        }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    @objc func place() {
        guard let window = field.window, let list = (contentView as? NSHostingView<ProjectList>)?.rootView else { return }
        let anchor = window.convertToScreen(field.convert(field.bounds, to: nil))
        let height = list.height, gap: CGFloat = 4
        var y = anchor.minY - gap - height
        if let visible = window.screen?.visibleFrame, y < visible.minY { y = anchor.maxY + gap }
        setFrame(NSRect(x: anchor.minX, y: y, width: max(anchor.width, 280), height: height), display: true)
        invalidateShadow()
    }

    func dismiss() {
        NotificationCenter.default.removeObserver(self)
        parent?.removeChildWindow(self)
        orderOut(nil)
    }
}

/// Takes the first click although its window is not key.
private final class ClickThroughHostingView: NSHostingView<ProjectList> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct ProjectList: View {
    let completion: ProjectCompletion
    let choose: (ProjectValue) -> Void

    private static let rowHeight: CGFloat = 30
    private static let padding: CGFloat = 5

    /// Up to 8 rows; more scroll.
    var height: CGFloat { CGFloat(min(completion.projects.count, 8)) * Self.rowHeight + 2 * Self.padding }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(completion.projects) { project in
                        InputLineRow(row: .project(project), isSelected: project.id == completion.selected?.id) { choose(project) }
                            .lineLimit(1)
                            .frame(height: Self.rowHeight)
                    }
                }
                .padding(Self.padding)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: completion.selected?.id, initial: true) { _, id in
                if let id { proxy.scrollTo(id) }
                if let project = completion.selected { VoiceOver.announce(InputLineModel.Row.project(project).spokenText) }
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.separator, lineWidth: 0.5))
    }
}
