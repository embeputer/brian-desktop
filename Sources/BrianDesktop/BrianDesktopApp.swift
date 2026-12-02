#if os(macOS)
import AppKit
import BrianClient
import SwiftUI

@main
struct BrianDesktopApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var updates = UpdateController()
    @StateObject private var model: DesktopModel
    @StateObject private var quickChat: QuickChatController
    @AppStorage(QuickChatController.enabledKey) private var quickChatEnabled = true

    init() {
        let shared = MainActor.assumeIsolated { DesktopModel() }
        _model = StateObject(wrappedValue: shared)
        _quickChat = StateObject(wrappedValue: MainActor.assumeIsolated { QuickChatController(model: shared) })
    }

    var body: some Scene {
        Window("Brian", id: "main") {
            ContentView(model: model)
                .environmentObject(updates)
                .environmentObject(quickChat)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 720)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(UpdatePromptCopy.checkForUpdatesMenu) {
                    updates.checkManually()
                }
                .disabled(!updates.menuEnabled)
            }
        }

        MenuBarExtra {
            QuickChatMenu(controller: quickChat)
        } label: {
            MenuBarBlobLabel()
        }

        Settings {
            TabView {
                GeneralSettingsView(model: model)
                    .tabItem { Label("General", systemImage: "gearshape") }
                ProvidersAndModelsSettingsView(model: model)
                    .tabItem { Label("Providers & Models", systemImage: "cpu") }
                AppearanceSettingsView()
                    .tabItem { Label("Appearance", systemImage: "paintbrush") }
                QuickChatSettingsView(controller: quickChat)
                    .frame(width: 460, height: 380)
                    .tabItem { Label("Quick chat", systemImage: "bubble.left") }
            }
        }
    }
}

private struct GeneralSettingsView: View {
    @ObservedObject var model: DesktopModel
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section("Setup") {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Conversational setup")
                            .font(.headline)
                        Text("Run the guided setup chat to configure your profile, voice, and memory vault.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Run Setup Chat…") {
                        model.openConversationalSetup()
                    }
                    .disabled(model.launchStep != .ready)
                }
            }
            Section("Permissions") {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Accessibility & Screen Recording")
                            .font(.headline)
                        Text("Clears stale macOS permission entries for Brian and opens System Settings so you can re-enable them cleanly.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Reset & Re-grant…") {
                        resetMacPermissions()
                    }
                }
            }
            Section("Reset") {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Reset Brian Desktop")
                            .font(.headline)
                        Text("Clears connection settings, pins, goals, projects, appearance, and returns to the welcome screen. Your ~/.brian memory vault and CLI configuration are not touched.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Reset…", role: .destructive) {
                        confirmReset = true
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 340)
        .alert("Reset Brian Desktop?", isPresented: $confirmReset) {
            Button("Cancel", role: .cancel) {}
            Button("Reset Brian Desktop", role: .destructive) {
                model.resetDesktop()
            }
        } message: {
            Text("This resets Brian Desktop's saved connection, pins, goals, projects, appearance, and blob settings, and returns to first-launch setup. Your ~/.brian data on disk will stay intact.")
        }
    }

    private func resetMacPermissions() {
        let bundleID = Bundle.main.bundleIdentifier ?? "dev.brian.desktop"
        for service in ["Accessibility", "ScreenCapture"] {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            process.arguments = ["reset", service, bundleID]
            try? process.run()
            process.waitUntilExit()
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Renders the user's chosen Brian blob as the macOS menu bar icon.
private struct MenuBarBlobLabel: View {
    @ObservedObject private var blobStore = BrianBlobStore.shared

    var body: some View {
        if let image = renderedImage {
            Image(nsImage: image)
                .accessibilityLabel(blobStore.displayName)
        } else {
            Text(blobStore.displayName)
        }
    }

    @MainActor
    private var renderedImage: NSImage? {
        let renderer = ImageRenderer(
            content: BrianBlobView(
                shape: blobStore.shape,
                color: blobStore.color,
                size: 18,
                state: .idle
            )
            .frame(width: 18, height: 18)
        )
        renderer.scale = 2
        guard let nsImage = renderer.nsImage else { return nil }
        nsImage.size = NSSize(width: 18, height: 18)
        nsImage.isTemplate = false
        return nsImage
    }
}

/// The menu bar item: summon the quick chat, bring back the full window, quit.
struct QuickChatMenu: View {
    @ObservedObject var controller: QuickChatController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Quick chat") { controller.show() }
        Button("Open Brian") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Divider()
        Button("Quit Brian") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// With the quick chat on, Brian stays in the menu bar after its window closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        let quickChat = UserDefaults.standard.object(forKey: QuickChatController.enabledKey) as? Bool ?? true
        return !quickChat
    }
}
#else
import Foundation

@main
enum BrianDesktopMain {
    static func main() {
        let message = "Brian Desktop is a macOS app. Run swift test on this OS to check the RPC client.\n"
        FileHandle.standardError.write(Data(message.utf8))
    }
}
#endif
