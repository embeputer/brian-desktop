#if os(macOS)
import AppKit
import BrianClient
import ScreenCaptureKit

/// A screenshot of the display under the pointer, without Brian's own windows,
/// scaled down and encoded as PNG for a prompt attachment.
enum ScreenGrab {
    static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    static func requestAccess() {
        CGRequestScreenCaptureAccess()
    }

    static func capture(maxWidth: Int = 1600) async -> PromptImage? {
        guard allowed else { return nil }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let mouse = NSEvent.mouseLocation
            let displayID = NSScreen.screens.first { $0.frame.contains(mouse) }
                .flatMap { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber }
                .map { CGDirectDisplayID($0.uint32Value) }
            guard let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else {
                return nil
            }
            let me = ProcessInfo.processInfo.processIdentifier
            let own = content.applications.filter { $0.processID == me }
            let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
            let config = SCStreamConfiguration()
            let scale = min(1, Double(maxWidth) / Double(display.width))
            config.width = max(1, Int(Double(display.width) * scale))
            config.height = max(1, Int(Double(display.height) * scale))
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let rep = NSBitmapImageRep(cgImage: image)
            guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
            return PromptImage(data: png, mimeType: "image/png")
        } catch {
            return nil
        }
    }
}
#endif
