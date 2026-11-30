#if os(macOS)
import AppKit
import ApplicationServices
import BrianClient
import CoreGraphics

/// Global triggers for the quick chat, from one CGEventTap:
///   - double-tap a Command key, or press both Command keys (from cmdcmd)
///   - hold Fn to talk, release to send (from function)
///
/// Needs Accessibility. Without it the tap cannot be created and a passive
/// global monitor still sees the Command gesture and Fn (it just cannot
/// swallow the Globe key's own action).
final class QuickChatHotkeys: @unchecked Sendable {
    var onSummon: @MainActor @Sendable () -> Void = {}
    var onTalkStart: @MainActor @Sendable () -> Void = {}
    var onTalkEnd: @MainActor @Sendable () -> Void = {}
    /// When false the Fn key is left alone entirely.
    var talkEnabled = true

    private static let fnKeyCode: Int64 = 63
    private static let leftCommandMask: UInt64 = 0x08   // NX_DEVICELCMDKEYMASK
    private static let rightCommandMask: UInt64 = 0x10  // NX_DEVICERCMDKEYMASK

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var fallback: [Any] = []
    // Touched only from the tap callback (serial) and start/stop.
    private var detector = DoubleTapDetector()
    private var fnPressed = false

    var isRunning: Bool { tap != nil || !fallback.isEmpty }
    var hasTap: Bool { tap != nil }

    static var accessibilityGranted: Bool { AXIsProcessTrusted() }

    static func requestAccessibility() {
        // The literal is kAXTrustedCheckOptionPrompt's value.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    func start() {
        guard !isRunning else { return }
        let mask: CGEventMask =
            (CGEventMask(1) << UInt64(CGEventType.flagsChanged.rawValue)) |
            (CGEventMask(1) << UInt64(CGEventType.keyDown.rawValue))
        let ref = Unmanaged.passUnretained(self).toOpaque()
        if let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: quickChatTapCallback,
            userInfo: ref
        ) {
            self.tap = tap
            source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
        } else {
            startFallback()
        }
    }

    /// Try again for the real tap, e.g. after Accessibility was granted.
    func rearm() {
        guard tap == nil else { return }
        stopFallback()
        start()
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        tap = nil
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        source = nil
        stopFallback()
    }

    private func startFallback() {
        guard fallback.isEmpty else { return }
        let flags = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            _ = self?.handleFlags(keyCode: Int64(event.keyCode), raw: UInt64(event.modifierFlags.rawValue),
                                  fnDown: event.modifierFlags.contains(.function))
        }
        let keys = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] _ in
            self?.handleKeyDown()
        }
        fallback = [flags, keys].compactMap { $0 }
    }

    private func stopFallback() {
        for monitor in fallback { NSEvent.removeMonitor(monitor) }
        fallback = []
    }

    fileprivate func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    fileprivate func handleKeyDown() {
        detector.otherKey()
    }

    /// Returns true when the event should be swallowed (only the Fn key).
    @discardableResult
    fileprivate func handleFlags(keyCode: Int64, raw: UInt64, fnDown: Bool) -> Bool {
        switch keyCode {
        case DoubleTapDetector.leftCommand, DoubleTapDetector.rightCommand:
            let mask = keyCode == DoubleTapDetector.leftCommand ? Self.leftCommandMask : Self.rightCommandMask
            let down = raw & mask != 0
            let now = ProcessInfo.processInfo.systemUptime
            if detector.commandKey(keyCode, isDown: down, at: now) {
                let callback = onSummon
                Task { @MainActor in callback() }
            }
            return false
        case Self.fnKeyCode:
            guard talkEnabled else { return false }
            if fnDown, !fnPressed {
                fnPressed = true
                let callback = onTalkStart
                Task { @MainActor in callback() }
            } else if !fnDown, fnPressed {
                fnPressed = false
                let callback = onTalkEnd
                Task { @MainActor in callback() }
            }
            return true
        default:
            // Another modifier joined: a chord, not a tap.
            detector.otherKey()
            return false
        }
    }
}

private func quickChatTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let hotkeys = Unmanaged<QuickChatHotkeys>.fromOpaque(userInfo).takeUnretainedValue()
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        hotkeys.reenable()
    case .keyDown:
        hotkeys.handleKeyDown()
    case .flagsChanged:
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let raw = event.flags.rawValue
        let fnDown = event.flags.contains(.maskSecondaryFn)
        if hotkeys.handleFlags(keyCode: keyCode, raw: raw, fnDown: fnDown) { return nil }
    default:
        break
    }
    return Unmanaged.passUnretained(event)
}
#endif
