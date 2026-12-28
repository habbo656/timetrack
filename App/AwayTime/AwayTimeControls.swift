import AppKit
import SwiftUI

// Native controls that the keyboard reaches also while "Keyboard navigation" is off in System Settings, since the
// Away Time dialog cannot be closed without an answer.

/// A radio button without a visible title. Tab goes to each one without choosing it, unlike in AppKit's groups, where it
/// skips all but the chosen one; the Space bar chooses the one with the focus, the arrow keys its neighbour.
struct RadioButton: NSViewRepresentable {
    /// What VoiceOver reads.
    let name: String
    /// Shared by the buttons the arrow keys move between.
    let group: String
    let isOn: Bool
    let focusesOnAppear: Bool
    let choose: () -> Void

    func makeNSView(context: Context) -> NSView {
        let button = GroupedRadioButton(radioButtonWithTitle: "", target: nil, action: #selector(GroupedRadioButton.choose))
        button.target = button
        button.imagePosition = .imageOnly
        button.focusesOnAppear = focusesOnAppear
        return button
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let button = view as? GroupedRadioButton else { return }
        button.group = group
        button.onChoose = choose
        button.state = isOn ? .on : .off
        button.setAccessibilityLabel(name)
    }
}

private final class GroupedRadioButton: NSButton {
    var group = ""
    var onChoose: () -> Void = {}
    var focusesOnAppear = false

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Once the window has set its own first responder.
        guard focusesOnAppear, window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            window?.makeFirstResponder(self)
        }
    }

    @objc func choose() { onChoose() }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .upArrow?, .leftArrow?: chooseNeighbour(-1)
        case .downArrow?, .rightArrow?: chooseNeighbour(1)
        default: super.keyDown(with: event)
        }
    }

    private func chooseNeighbour(_ offset: Int) {
        guard let window, let content = window.contentView else { return }
        // Top to bottom.
        let buttons = Self.buttons(in: content).filter { $0.group == group }
            .sorted { $0.convert($0.bounds, to: nil).minY > $1.convert($1.bounds, to: nil).minY }
        guard let index = buttons.firstIndex(of: self), buttons.indices.contains(index + offset) else { return }
        let neighbour = buttons[index + offset]
        neighbour.choose()
        window.makeFirstResponder(neighbour)
    }

    private static func buttons(in view: NSView) -> [GroupedRadioButton] {
        view.subviews.flatMap { ($0 as? GroupedRadioButton).map { [$0] } ?? buttons(in: $0) }
    }
}

/// A popup button; the Space bar opens its menu.
struct PopUpButton: NSViewRepresentable {
    /// What VoiceOver reads.
    let name: String
    let items: [(id: UUID, title: String)]
    @Binding var selection: UUID?

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = KeyboardPopUpButton(frame: .zero, pullsDown: false)
        button.target = context.coordinator
        button.action = #selector(Coordinator.choose)
        button.setAccessibilityLabel(name)
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.parent = self
        button.isEnabled = context.environment.isEnabled
        if button.itemArray.map(\.representedObject) as? [UUID] != items.map(\.id) || button.itemTitles != items.map(\.title) {
            button.removeAllItems()
            // Not `addItem(withTitle:)`, which removes an item with the same title.
            for item in items {
                let menuItem = NSMenuItem(title: item.title, action: nil, keyEquivalent: "")
                menuItem.representedObject = item.id
                button.menu?.addItem(menuItem)
            }
        }
        button.selectItem(at: items.firstIndex { $0.id == selection } ?? -1)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    @MainActor
    final class Coordinator: NSObject {
        var parent: PopUpButton

        init(parent: PopUpButton) { self.parent = parent }

        @objc func choose(_ button: NSPopUpButton) {
            parent.selection = button.selectedItem?.representedObject as? UUID
        }
    }
}

private final class KeyboardPopUpButton: NSPopUpButton {
    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }
}
