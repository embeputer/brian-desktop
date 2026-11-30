#if os(macOS)
import SwiftUI

struct QuickChatSettingsView: View {
    @ObservedObject var controller: QuickChatController
    @AppStorage(QuickChatController.enabledKey) private var enabled = true
    @AppStorage(QuickChatController.voiceKey) private var voice = true
    @AppStorage(QuickChatController.speakKey) private var speak = false
    @AppStorage(QuickChatController.screenshotKey) private var screenshot = true

    var body: some View {
        Form {
            Section {
                Toggle("Quick chat", isOn: $enabled)
                Text("Double-tap ⌘ (or press both ⌘ keys) for a small chat window on any screen. Needs Accessibility access.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Attach a screenshot when it opens", isOn: $screenshot)
                    .disabled(!enabled)
                Toggle("Hold Fn to talk", isOn: $voice)
                    .disabled(!enabled)
                Toggle("Speak replies aloud", isOn: $speak)
                    .disabled(!enabled)
                Text("Replies to something you said are always spoken. This also reads replies to typed prompts. Screenshots need Screen Recording, voice needs Microphone and Speech Recognition, and screenshots only work with a local Brian.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Quick chat")
            }
        }
        .formStyle(.grouped)
        .onChange(of: enabled) { _, _ in controller.applySettings() }
        .onChange(of: voice) { _, _ in controller.applySettings() }
        .onChange(of: speak) { _, _ in controller.applySettings() }
        .onChange(of: screenshot) { _, on in controller.setAttachScreenshot(on) }
    }
}
#endif
