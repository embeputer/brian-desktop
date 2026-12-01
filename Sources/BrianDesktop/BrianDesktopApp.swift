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

        MenuBarExtra("Brian", systemImage: "bubble.left.fill") {
            QuickChatMenu(controller: quickChat)
        }

        Settings {
            TabView {
                AppearanceSettingsView()
                    .tabItem { Label("Appearance", systemImage: "paintbrush") }
                QuickChatSettingsView(controller: quickChat)
                    .frame(width: 460, height: 380)
                    .tabItem { Label("Quick chat", systemImage: "bubble.left") }
            }
        }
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
