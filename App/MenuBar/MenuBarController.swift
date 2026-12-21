import AppKit
import KeyboardShortcuts
import SwiftUI

/// Owns the menu bar status item. An `NSStatusItem` (rather than SwiftUI's `MenuBarExtra`) is used
/// because the spec needs a tooltip on the icon. The menu is rebuilt each time it opens.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    /// The prototype's mock actions, provided by the app delegate.
    struct Actions {
        var status: () -> MenuBarStatus
        var setTracking: (Bool) -> Void
        var openInputLine: () -> Void
        var openReport: () -> Void
        var canSimulateAwayTime: () -> Bool
        var simulateAwayTime: () -> Void
    }

    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let actions: Actions
    private let menu = NSMenu()

    /// `--menu-bar-display` applies to this run only, until a display is chosen in the menu.
    private var launchDisplay = LaunchOptions.menuBarDisplay

    private var display: MenuBarDisplay {
        get {
            launchDisplay
                ?? UserDefaults.standard.string(forKey: MenuBarDisplay.defaultsKey).flatMap(MenuBarDisplay.init)
                ?? .iconOnly
        }
        set {
            launchDisplay = nil
            UserDefaults.standard.set(newValue.rawValue, forKey: MenuBarDisplay.defaultsKey)
        }
    }

    init(actions: Actions) {
        self.actions = actions
        super.init()
        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        menu.delegate = self
        statusItem.menu = menu
        refresh()
        // Keeps the running duration and today's total current while the clock runs.
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                self?.refresh()
            }
        }
    }

    func refresh() {
        let status = actions.status()
        guard let button = statusItem.button else { return }
        button.image = NSImage(systemSymbolName: status.symbolName, accessibilityDescription: String(localized: "Timetrack"))
        button.title = status.buttonTitle(display)
        button.toolTip = status.tooltip
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild(menu, status: actions.status())
    }

    private func rebuild(_ menu: NSMenu, status: MenuBarStatus) {
        menu.removeAllItems()

        let header = NSMenuItem()
        let hosting = NSHostingView(rootView: MenuBarHeader(status: status))
        hosting.frame.size = hosting.fittingSize
        header.view = hosting
        menu.addItem(header)
        menu.addItem(.separator())

        let stop = item(String(localized: "Stop Tracking"), #selector(stopTracking), key: ".")
        if !status.isTracking { stop.action = nil } // disabled while idle
        menu.addItem(stop)
        let inputLine = item(String(localized: "Open Input Line…"), #selector(openInputLine))
        inputLine.setShortcut(for: .openInputLine)
        menu.addItem(inputLine)
        menu.addItem(item(String(localized: "Open Report…"), #selector(openReport), key: "r"))
        menu.addItem(.separator())
        // No function in the prototype: Projects and Settings #13.
        menu.addItem(item(String(localized: "Manage Projects…"), #selector(noFunctionYet)))
        menu.addItem(item(String(localized: "Settings…"), #selector(noFunctionYet), key: ","))
        menu.addItem(.separator())
        menu.addItem(prototypeItem(status: status))
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Quit Timetrack"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    /// Mock controls for clicking through the prototype; removed once real tracking arrives (#16).
    private func prototypeItem(status: MenuBarStatus) -> NSMenuItem {
        let submenu = NSMenu()
        let tracking = item(String(localized: "Tracking"), #selector(toggleTracking))
        tracking.state = status.isTracking ? .on : .off
        submenu.addItem(tracking)
        let away = item(String(localized: "Simulate Away Time"), #selector(simulateAwayTime))
        if !actions.canSimulateAwayTime() { away.action = nil } // needs a running Time Entry
        submenu.addItem(away)
        submenu.addItem(.separator())
        submenu.addItem(.sectionHeader(title: String(localized: "Menu Bar Shows")))
        for option in MenuBarDisplay.allCases {
            let entry = item(option.title, #selector(chooseDisplay(_:)))
            entry.representedObject = option.rawValue
            entry.state = option == display ? .on : .off
            submenu.addItem(entry)
        }
        let parent = NSMenuItem(title: String(localized: "Prototype"), action: nil, keyEquivalent: "")
        parent.submenu = submenu
        return parent
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func stopTracking() {
        actions.setTracking(false)
        refresh()
    }

    @objc private func toggleTracking() {
        actions.setTracking(!actions.status().isTracking)
        refresh()
    }

    @objc private func chooseDisplay(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let option = MenuBarDisplay(rawValue: raw) else { return }
        display = option
        refresh()
    }

    @objc private func simulateAwayTime() {
        actions.simulateAwayTime()
    }

    @objc private func openInputLine() {
        actions.openInputLine()
    }

    @objc private func openReport() {
        actions.openReport()
    }

    @objc private func noFunctionYet() {}

    // MARK: Debug

    /// Plain-text rendering of icon, title, tooltip and menu, for `--describe-menubar`.
    func describe() -> String {
        let status = actions.status()
        rebuild(menu, status: status)
        var lines = [
            "icon: \(status.symbolName)",
            "title: \(statusItem.button?.title ?? "")",
            "tooltip: \(status.tooltip.replacingOccurrences(of: "\n", with: " | "))",
            "menu:",
        ]
        func walk(_ menu: NSMenu, indent: String) {
            for item in menu.items {
                if item.isSeparatorItem { lines.append("\(indent)---"); continue }
                if item.view != nil { lines.append("\(indent)[header]"); continue }
                let mark = item.state == .on ? "✓ " : ""
                let flags = [item.action == nil && item.submenu == nil && !item.isSectionHeader ? "disabled" : nil,
                             item.keyEquivalent.isEmpty ? nil : Self.shortcut(item)].compactMap { $0 }
                lines.append("\(indent)\(mark)\(item.title)\(flags.isEmpty ? "" : " (\(flags.joined(separator: ", ")))")")
                if let submenu = item.submenu { walk(submenu, indent: indent + "  ") }
            }
        }
        walk(menu, indent: "  ")
        return lines.joined(separator: "\n")
    }

    /// "⌘R", "⌃⌥Space".
    private static func shortcut(_ item: NSMenuItem) -> String {
        let flags = item.keyEquivalentModifierMask
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let key = item.keyEquivalent == " " ? "Space" : item.keyEquivalent.uppercased()
        return symbols.filter { flags.contains($0.0) }.map(\.1).joined() + key
    }
}
