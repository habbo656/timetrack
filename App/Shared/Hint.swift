import AppKit
import SwiftUI
import TimetrackCore

extension DiscardedTimeEntry {
    /// The hint naming the discarded Activity and its Project, if any.
    var hint: String {
        if let projectName {
            String(localized: "“\(activityDescription)” (\(projectName)) was not recorded: it lasted less than a minute.",
                   comment: "Hint after a Time Entry under a minute was discarded; Activity and Project")
        } else {
            String(localized: "“\(activityDescription)” was not recorded: it lasted less than a minute.",
                   comment: "Hint after a Time Entry under a minute was discarded; Activity without Project")
        }
    }
}

/// Briefly shows a hint as a floating, non-activating panel where the Input Line opens, above all apps,
/// full-screen ones included; it fades after a few seconds or on a click.
@MainActor
final class HintController {
    /// The hint's view. It never sizes the panel itself: with the window's size tied to the SwiftUI
    /// content (`NSHostingController.sizingOptions = .preferredContentSize`), replacing a visible hint
    /// made AppKit's constraint-driven resize and `setFrame` re-trigger each other until the stack overflowed.
    /// Nor is it the panel's content view itself, but inside a plain one: as the content view it resized the
    /// panel even without sizing options.
    private lazy var hosting: NSHostingView<HintView> = {
        let view = NSHostingView(rootView: HintView(text: "", dismiss: {}))
        view.sizingOptions = []
        view.autoresizingMask = [.width, .height]
        return view
    }()
    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                            backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        let content = NSView()
        hosting.frame = content.bounds
        content.addSubview(hosting)
        panel.contentView = content
        return panel
    }()
    private var hideTask: Task<Void, Never>?
    /// The widest a hint gets; longer text wraps.
    private static let maxWidth: CGFloat = 480

    /// Shows `text`, replacing a hint that is still visible. VoiceOver reads `announcement`, by default the text.
    @discardableResult
    func show(_ text: String, announcing announcement: String? = nil, for duration: Duration = .seconds(4)) -> NSPanel {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let maxWidth = min(Self.maxWidth, visible.width - 40)
            var view = HintView(text: text) { [weak self] in self?.close() }
            // Measured apart from the panel, for a given width: `fittingSize` knows only the unwrapped one.
            let fitting = NSHostingController(rootView: view)
                .sizeThatFits(in: NSSize(width: maxWidth, height: .greatestFiniteMagnitude))
            view.availableWidth = maxWidth
            hosting.rootView = view
            let size = NSSize(width: fitting.width.rounded(.up), height: fitting.height.rounded(.up))
            let top = visible.maxY - visible.height * 0.2
            let frame = NSRect(x: visible.midX - size.width / 2, y: top - size.height, width: size.width, height: size.height)
            panel.setFrame(panel.backingAlignedRect(frame, options: .alignAllEdgesNearest), display: false)
        }
        panel.orderFrontRegardless()
        AccessibilityNotification.Announcement(announcement ?? text).post()
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.close()
        }
        return panel
    }

    /// The panel while it shows a hint.
    var visiblePanel: NSPanel? { panel.isVisible ? panel : nil }

    func close() {
        hideTask?.cancel()
        hideTask = nil
        panel.orderOut(nil)
    }
}

private struct HintView: View {
    let text: String
    /// The width the hint was measured for, centred in the panel: laid out in the measured size instead,
    /// text that just fits wraps once more.
    var availableWidth: CGFloat?
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(verbatim: text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator, lineWidth: 0.5))
        .contentShape(Rectangle())
        .onTapGesture(perform: dismiss)
        .frame(width: availableWidth)
    }
}
