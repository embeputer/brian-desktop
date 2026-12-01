#if os(macOS)
import AppKit
import SwiftUI

/// The floating mini window (from cmdcmd's popup): bottom-center of the screen
/// under the pointer, above full-screen apps, on every Space. It takes keyboard
/// focus when it opens; Esc or a click elsewhere dismisses it.
@MainActor
final class QuickChatPanel {
    private var panel: KeyPanel?
    private var keyMonitor: Any?
    private var clickMonitor: Any?

    var onDismiss: () -> Void = {}
    var isVisible: Bool { panel?.isVisible == true }

    private static let size = NSSize(width: 680, height: 540)

    func present<Content: View>(_ content: Content) {
        if let panel, panel.isVisible {
            focus(panel)
            return
        }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        let frame = NSRect(
            x: visible.midX - Self.size.width / 2,
            y: visible.minY + 4,
            width: Self.size.width,
            height: Self.size.height
        )

        let panel = KeyPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isMovableByWindowBackground = true
        panel.onEscape = { [weak self] in self?.dismiss() }
        panel.contentView = NSHostingView(rootView: content)
        self.panel = panel

        var start = frame
        start.origin.y -= 22
        panel.setFrame(start, display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(frame, display: true)
            panel.animator().alphaValue = 1
        }
        focus(panel)

        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, let panel = self.panel else { return }
            if !panel.frame.contains(NSEvent.mouseLocation) {
                Task { @MainActor in self.dismiss() }
            }
        }
    }

    func dismiss() {
        guard let panel else { return }
        self.panel = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        onDismiss()
        var target = panel.frame
        target.origin.y -= 16
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(target, display: true)
            panel.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor in
                panel.orderOut(nil)
                panel.close()
            }
        })
    }

    private func focus(_ panel: KeyPanel) {
        panel.makeKeyAndOrderFront(nil)
    }
}

/// A borderless panel that can take keyboard focus (needed for the text field).
private final class KeyPanel: NSPanel {
    var onEscape: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) {
        onEscape()
    }
}
#endif
