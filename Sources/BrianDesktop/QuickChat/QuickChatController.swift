#if os(macOS)
import AppKit
import BrianClient
import Combine
import SwiftUI

/// Owns the quick chat: the global triggers, the floating panel, the screenshot
/// and voice attachments, and spoken replies. It talks to Brian through the
/// same `DesktopModel` the main window uses, so both show one conversation.
@MainActor
final class QuickChatController: ObservableObject {
    static let enabledKey = "dev.brian.desktop.quickChat.enabled"
    static let voiceKey = "dev.brian.desktop.quickChat.voice"
    static let speakKey = "dev.brian.desktop.quickChat.speak"
    static let screenshotKey = "dev.brian.desktop.quickChat.screenshot"

    let model: DesktopModel
    let voice = VoiceInput()

    @Published var draft = ""
    @Published private(set) var screenshot: PromptImage?
    @Published private(set) var isCapturing = false
    @Published var attachScreenshot: Bool
    @Published private(set) var notice: String?
    @Published private(set) var workStartedAt: Date?
    @Published private(set) var needsAccessibility = false

    /// Set by the main window so the panel can bring it forward.
    var openMainWindow: () -> Void = { NSApp.activate(ignoringOtherApps: true) }

    private let hotkeys = QuickChatHotkeys()
    private let panel = QuickChatPanel()
    private let speaker = ReplySpeaker()
    private var started = false
    private var cancellables = Set<AnyCancellable>()
    private var awaitingSpokenReply = false
    private var sendOnVoiceFinish = false
    private var captureTask: Task<Void, Never>?
    private var permissionTimer: Timer?

    init(model: DesktopModel) {
        self.model = model
        let defaults = UserDefaults.standard
        attachScreenshot = defaults.object(forKey: Self.screenshotKey) as? Bool ?? true
        hotkeys.onSummon = { [weak self] in self?.toggle() }
        hotkeys.onTalkStart = { [weak self] in self?.beginTalking() }
        hotkeys.onTalkEnd = { [weak self] in self?.endTalking() }
        voice.onFinished = { [weak self] text in self?.voiceFinished(text) }
        voice.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        model.$snapshot
            .removeDuplicates()
            .sink { [weak self] snapshot in self?.sessionChanged(snapshot) }
            .store(in: &cancellables)
        panel.onDismiss = { [weak self] in self?.panelClosed() }
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in self?.model.stop() }
            .store(in: &cancellables)
    }

    // MARK: settings

    var isEnabled: Bool { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
    var voiceEnabled: Bool { UserDefaults.standard.object(forKey: Self.voiceKey) as? Bool ?? true }
    var speaksReplies: Bool { UserDefaults.standard.object(forKey: Self.speakKey) as? Bool ?? false }

    func setAttachScreenshot(_ on: Bool) {
        attachScreenshot = on
        UserDefaults.standard.set(on, forKey: Self.screenshotKey)
        if !on {
            captureTask?.cancel()
            screenshot = nil
            isCapturing = false
        } else if panel.isVisible {
            captureScreenshot()
        }
    }

    /// Install or remove the global triggers to match the saved settings.
    func applySettings() {
        hotkeys.talkEnabled = voiceEnabled
        if isEnabled {
            if !QuickChatHotkeys.accessibilityGranted { QuickChatHotkeys.requestAccessibility() }
            hotkeys.start()
            watchPermissions()
        } else {
            hotkeys.stop()
            permissionTimer?.invalidate()
            permissionTimer = nil
            needsAccessibility = false
            hidePanel()
        }
        if !speaksReplies { speaker.stop() }
    }

    func start() {
        guard !started else { return }
        started = true
        applySettings()
    }

    private func watchPermissions() {
        needsAccessibility = !QuickChatHotkeys.accessibilityGranted
        guard permissionTimer == nil else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let granted = QuickChatHotkeys.accessibilityGranted
                if granted, !self.hotkeys.hasTap { self.hotkeys.rearm() }
                self.needsAccessibility = !granted
            }
        }
    }

    // MARK: showing and hiding

    func toggle() {
        panel.isVisible ? hidePanel() : show()
    }

    func show() {
        guard isEnabled else { return }
        model.connectIfNeeded()
        notice = nil
        if attachScreenshot { captureScreenshot() }
        panel.present(QuickChatView(controller: self, model: model))
    }

    func hidePanel() {
        if panel.isVisible { panel.dismiss() }
    }

    private func panelClosed() {
        voice.cancel()
        sendOnVoiceFinish = false
        captureTask?.cancel()
        isCapturing = false
        screenshot = nil
    }

    // MARK: attachments

    private func captureScreenshot() {
        guard model.settings?.mode != .remote else { return }
        guard ScreenGrab.allowed else {
            ScreenGrab.requestAccess()
            notice = "Allow Screen Recording to attach screenshots."
            return
        }
        captureTask?.cancel()
        isCapturing = true
        captureTask = Task { [weak self] in
            // Let the panel finish appearing so it is not the thing being photographed.
            let image = await ScreenGrab.capture()
            guard let self, !Task.isCancelled else { return }
            self.screenshot = image
            self.isCapturing = false
        }
    }

    func removeScreenshot() {
        captureTask?.cancel()
        screenshot = nil
        isCapturing = false
    }

    // MARK: voice

    private func beginTalking() {
        guard isEnabled, voiceEnabled else { return }
        speaker.stop()
        if !panel.isVisible { show() }
        if voice.start() {
            notice = nil
            sendOnVoiceFinish = true
        } else {
            notice = voice.problem
        }
    }

    private func endTalking() {
        guard voice.isListening else { return }
        voice.finish()
    }

    /// The mic button: tap to start, tap to stop and send.
    func toggleMic() {
        if voice.isListening {
            endTalking()
        } else if voice.start() {
            notice = nil
            sendOnVoiceFinish = true
        } else {
            notice = voice.problem
        }
    }

    private func voiceFinished(_ text: String) {
        let send = sendOnVoiceFinish
        sendOnVoiceFinish = false
        guard !text.isEmpty else {
            notice = "Didn't catch that."
            return
        }
        draft = text
        if send { submit(spoken: true) }
    }

    // MARK: sending

    var canSubmit: Bool {
        model.snapshot.canSend && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !voice.isListening
    }

    func submit(spoken: Bool = false) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard model.snapshot.canSend else {
            notice = "Brian isn't ready yet."
            return
        }
        let images = screenshot.map { [$0] } ?? []
        if model.send(text, images: images) {
            draft = ""
            notice = nil
            screenshot = nil
            awaitingSpokenReply = spoken || speaksReplies
        }
    }

    func stopWork() {
        model.abort()
        speaker.stop()
    }

    func answer(_ dialog: PendingDialog, confirmed: Bool? = nil, value: String? = nil) {
        model.answerDialog(id: dialog.id, confirmed: confirmed, value: value)
    }

    // MARK: session changes

    private func sessionChanged(_ snapshot: SessionSnapshot) {
        switch snapshot.phase {
        case .streaming:
            if workStartedAt == nil { workStartedAt = Date() }
        default:
            let wasWorking = workStartedAt != nil
            workStartedAt = nil
            if wasWorking, awaitingSpokenReply,
               let reply = snapshot.messages.last(where: { $0.role == .assistant && $0.isComplete && !$0.text.isEmpty }) {
                speaker.say(reply.text)
            }
            if wasWorking { awaitingSpokenReply = false }
        }
    }
}
#endif
