#if os(macOS)
import AppKit
import BrianClient
import Foundation
import SwiftUI

struct ConversationalSetupMessage: Identifiable, Equatable {
    enum Role {
        case brian
        case user
    }

    let id = UUID()
    let role: Role
    let text: String
}

@MainActor
final class ConversationalSetupState: ObservableObject {
    enum Step: Equatable {
        case name
        case nickname
        case email
        case occupation
        case about
        case voice
        case provider
        case wake
        case applying
        case finished
        case failed(String)

        var isOptional: Bool {
            switch self {
            case .nickname, .email, .occupation, .about, .voice:
                return true
            case .name, .provider, .wake, .applying, .finished, .failed:
                return false
            }
        }

        var placeholder: String {
            switch self {
            case .name: return "Your full name…"
            case .nickname: return "What people call you…"
            case .email: return "you@example.com"
            case .occupation: return "Work, school, what you're building…"
            case .about: return "Anything helpful for Brian to know…"
            case .voice: return "e.g. concise and direct, casual, warm…"
            case .provider, .wake, .applying, .finished, .failed: return ""
            }
        }
    }

    @Published var step: Step = .name
    @Published var messages: [ConversationalSetupMessage] = [
        ConversationalSetupMessage(
            role: .brian,
            text: "Hey — I'm Brian. Since this is our first time meeting, let's get your profile and memory vault set up.\n\nWhat's your full name?"
        )
    ]
    @Published var draft = ""
    @Published var connectedProviders: Set<String> = []
    @Published var waitingForProvider: String?

    private var name = ""
    private var nickname: String?
    private var email: String?
    private var occupation: String?
    private var about: String?
    private var voice: String?
    private var wakeChoice = true
    private var authPollTimer: Timer?

    func submitDraft() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        draft = ""
        messages.append(ConversationalSetupMessage(role: .user, text: trimmed))
        advance(with: trimmed)
    }

    func skipCurrentStep() {
        guard step.isOptional else { return }
        draft = ""
        messages.append(ConversationalSetupMessage(role: .user, text: "Skip"))
        advance(with: nil)
    }

    private func advance(with value: String?) {
        switch step {
        case .name:
            name = value ?? ""
            let first = name.split(separator: " ").first.map(String.init) ?? name
            step = .nickname
            messages.append(ConversationalSetupMessage(
                role: .brian,
                text: "Nice to meet you, \(first). What do people usually call you? (You can skip any of these.)"
            ))
        case .nickname:
            nickname = value
            step = .email
            messages.append(ConversationalSetupMessage(
                role: .brian,
                text: "What's your email address?"
            ))
        case .email:
            email = value
            step = .occupation
            messages.append(ConversationalSetupMessage(
                role: .brian,
                text: "What do you spend most of your time on — work, school, projects?"
            ))
        case .occupation:
            occupation = value
            step = .about
            messages.append(ConversationalSetupMessage(
                role: .brian,
                text: "Anything else I should keep in mind about you?"
            ))
        case .about:
            about = value
            step = .voice
            messages.append(ConversationalSetupMessage(
                role: .brian,
                text: "How should I sound when I talk or write for you?"
            ))
        case .voice:
            voice = value
            step = .provider
            messages.append(ConversationalSetupMessage(
                role: .brian,
                text: "Next, let's connect an AI provider. You can sign in with Grok (xAI) or ChatGPT Codex via OAuth, or connect another provider in Terminal."
            ))
        case .provider, .wake, .applying, .finished, .failed:
            break
        }
    }

    func refreshProviderAuth(model: DesktopModel) {
        let executablePath = model.executablePath
        let remoteEndpoint = model.workbench.remoteEndpoint
        guard remoteEndpoint != nil || !executablePath.isEmpty else { return }
        let workingDirectory = URL(fileURLWithPath: model.workingDirectoryPath)
        let environment = ProcessInfo.processInfo.environment
        DispatchQueue.global(qos: .userInitiated).async {
            let runner: DirectoryCommandRunning = remoteEndpoint.map { RemoteServeCommandRunner(endpoint: $0) }
                ?? ProcessCommandRunner()
            let client = BrianCliClient(
                executable: URL(fileURLWithPath: remoteEndpoint != nil ? "/usr/bin/env" : executablePath),
                workingDirectory: workingDirectory,
                environment: environment,
                runner: runner
            )
            var found: Set<String> = []
            for provider in BrianCli.connectionProviders {
                if let output = try? client.run(.authCheck(provider: provider)),
                   let auth = BrianCli.auth(from: output.stdout),
                   auth.status == "ok" {
                    found.insert(provider)
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.connectedProviders = found
                if let waiting = self.waitingForProvider, found.contains(waiting) {
                    self.waitingForProvider = nil
                    self.stopPollingAuth()
                }
            }
        }
    }

    func startProviderSignIn(_ provider: String?, model: DesktopModel) {
        let executablePath = model.executablePath
        guard !executablePath.isEmpty else { return }
        Self.launchConnectInTerminal(executablePath: executablePath, provider: provider)
        if let provider {
            waitingForProvider = provider
            startPollingAuth(model: model)
        }
    }

    func finishProviderStep(model: DesktopModel) {
        stopPollingAuth()
        waitingForProvider = nil
        let label: String
        if connectedProviders.contains("xai") && connectedProviders.contains("openai-codex") {
            label = "Connected Grok and ChatGPT Codex"
        } else if connectedProviders.contains("xai") {
            label = "Connected Grok (xAI)"
        } else if connectedProviders.contains("openai-codex") {
            label = "Connected ChatGPT Codex"
        } else {
            label = "Skip for now"
        }
        messages.append(ConversationalSetupMessage(role: .user, text: label))
        if model.workbench.remoteEndpoint != nil {
            wakeChoice = false
            runSetup(model: model)
            return
        }
        step = .wake
        messages.append(ConversationalSetupMessage(
            role: .brian,
            text: "Last thing — want me to stay awake in the background so routines, audit, and messaging keep running when this window is closed?"
        ))
    }

    private func startPollingAuth(model: DesktopModel) {
        stopPollingAuth()
        authPollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshProviderAuth(model: model)
            }
        }
    }

    func stopPollingAuth() {
        authPollTimer?.invalidate()
        authPollTimer = nil
    }

    static func launchConnectInTerminal(executablePath: String, provider: String?) {
        let escapedPath = executablePath.replacingOccurrences(of: "'", with: "'\\''")
        let providerArg: String
        if let provider, !provider.isEmpty {
            let escapedProvider = provider.replacingOccurrences(of: "'", with: "'\\''")
            providerArg = " '\(escapedProvider)'"
        } else {
            providerArg = ""
        }
        let script = """
        #!/bin/sh
        clear
        '\(escapedPath)' connect\(providerArg)
        echo ""
        echo "Done. You can close this window and return to Brian Desktop."
        """
        let filename = "brian-connect-\(UUID().uuidString.prefix(8)).command"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            NSWorkspace.shared.open(url)
        } catch {
            // Fall back silently if temp script cannot be created
        }
    }

    func chooseWake(_ wake: Bool, model: DesktopModel) {
        wakeChoice = wake
        messages.append(ConversationalSetupMessage(
            role: .user,
            text: wake ? "Yes, keep Brian awake" : "Not right now"
        ))
        runSetup(model: model)
    }

    func retry(model: DesktopModel) {
        runSetup(model: model)
    }

    private func runSetup(model: DesktopModel) {
        step = .applying
        let command = BrianCliCommand.setup(
            name: name,
            nickname: nickname,
            email: email,
            occupation: occupation,
            about: about,
            voice: voice,
            wake: wakeChoice
        )
        let executablePath = model.executablePath
        let remoteEndpoint = model.workbench.remoteEndpoint
        let workingDirectory = URL(fileURLWithPath: model.workingDirectoryPath)
        let environment = ProcessInfo.processInfo.environment

        DispatchQueue.global(qos: .userInitiated).async {
            let runner: DirectoryCommandRunning = remoteEndpoint.map { RemoteServeCommandRunner(endpoint: $0) }
                ?? ProcessCommandRunner()
            let client = BrianCliClient(
                executable: URL(fileURLWithPath: remoteEndpoint != nil ? "/usr/bin/env" : executablePath),
                workingDirectory: workingDirectory,
                environment: environment,
                runner: runner
            )
            let result = Result { try client.run(command) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                switch result {
                case .success(let output):
                    if output.status == 0 {
                        self.step = .finished
                        self.messages.append(ConversationalSetupMessage(
                            role: .brian,
                            text: "All set — I've created your memory vault and saved your profile. Ready whenever you are."
                        ))
                    } else {
                        let detail = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                        let fallback = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                        let reason = !detail.isEmpty ? detail : (!fallback.isEmpty ? fallback : "brian setup exited with status \(output.status).")
                        self.step = .failed(reason)
                        self.messages.append(ConversationalSetupMessage(
                            role: .brian,
                            text: "I hit a snag running setup: \(reason)"
                        ))
                    }
                case .failure(let error):
                    let reason = error.localizedDescription
                    self.step = .failed(reason)
                    self.messages.append(ConversationalSetupMessage(
                        role: .brian,
                        text: "I hit a snag running setup: \(reason)"
                    ))
                }
            }
        }
    }
}

struct ConversationalSetupView: View {
    @ObservedObject var model: DesktopModel
    @StateObject private var state = ConversationalSetupState()
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button {
                    model.skipConversationalSetup()
                } label: {
                    Text("Skip setup")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(BrianTheme.secondaryInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 4)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        ForEach(state.messages) { message in
                            messageRow(message)
                                .id(message.id)
                        }

                        if state.step == .provider {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 8) {
                                    let xaiConnected = state.connectedProviders.contains("xai")
                                    let codexConnected = state.connectedProviders.contains("openai-codex")
                                    BrianPrimaryButton(title: xaiConnected ? "Grok connected" : "Sign in with Grok") {
                                        state.startProviderSignIn("xai", model: model)
                                    }
                                    BrianSecondaryButton(title: codexConnected ? "Codex connected" : "Sign in with ChatGPT Codex") {
                                        state.startProviderSignIn("openai-codex", model: model)
                                    }
                                }
                                HStack(spacing: 8) {
                                    BrianSecondaryButton(title: "Other provider / API key") {
                                        state.startProviderSignIn(nil, model: model)
                                    }
                                    BrianSecondaryButton(title: state.connectedProviders.isEmpty ? "Skip for now" : "Continue") {
                                        state.finishProviderStep(model: model)
                                    }
                                }
                                if state.waitingForProvider != nil {
                                    HStack(spacing: 6) {
                                        ProgressView()
                                            .controlSize(.small)
                                        Text("Finish sign-in in Terminal & your browser — Brian will detect it automatically.")
                                            .font(.system(size: 12))
                                            .foregroundStyle(BrianTheme.secondaryInk)
                                    }
                                }
                            }
                            .padding(.leading, 28)
                            .id("provider-actions")
                            .onAppear { state.refreshProviderAuth(model: model) }
                        } else if state.step == .wake {
                            HStack(spacing: 8) {
                                BrianPrimaryButton(title: "Yes, keep Brian awake") {
                                    state.chooseWake(true, model: model)
                                }
                                BrianSecondaryButton(title: "Not right now") {
                                    state.chooseWake(false, model: model)
                                }
                            }
                            .padding(.leading, 28)
                            .id("wake-actions")
                        } else if state.step == .applying {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Setting up your memory vault…")
                                    .font(.system(size: 13))
                                    .foregroundStyle(BrianTheme.secondaryInk)
                            }
                            .padding(.leading, 28)
                            .id("applying")
                        } else if state.step == .finished {
                            HStack(spacing: 8) {
                                BrianPrimaryButton(title: "Start chatting") {
                                    model.completeConversationalSetup()
                                }
                            }
                            .padding(.leading, 28)
                            .id("finished")
                        } else if case .failed = state.step {
                            HStack(spacing: 8) {
                                BrianPrimaryButton(title: "Retry") {
                                    state.retry(model: model)
                                }
                                BrianSecondaryButton(title: "Continue to chat") {
                                    model.skipConversationalSetup()
                                }
                            }
                            .padding(.leading, 28)
                            .id("failed")
                        }
                    }
                    .frame(maxWidth: 680, alignment: .leading)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: state.messages.count) { _, _ in
                    scrollToBottom(proxy)
                }
                .onChange(of: state.step) { _, _ in
                    scrollToBottom(proxy)
                }
            }

            if showsComposer {
                composer
                    .frame(maxWidth: 680)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 18)
                    .padding(.top, 8)
            }
        }
        .background(BrianTheme.canvas)
        .onAppear { inputFocused = true }
        .onDisappear { state.stopPollingAuth() }
    }

    private var showsComposer: Bool {
        switch state.step {
        case .name, .nickname, .email, .occupation, .about, .voice:
            return true
        case .provider, .wake, .applying, .finished, .failed:
            return false
        }
    }

    @ViewBuilder
    private func messageRow(_ message: ConversationalSetupMessage) -> some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 80)
                Text(message.text)
                    .font(.system(size: 14.5))
                    .foregroundStyle(BrianTheme.ink)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 10)
                    .background(BrianTheme.userBubble, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        case .brian:
            HStack(alignment: .top, spacing: 12) {
                BrianMark(size: 16)
                    .padding(.top, 3)
                Text(message.text)
                    .font(.system(size: 14.5))
                    .foregroundStyle(BrianTheme.ink)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 40)
            }
        }
    }

    private var composer: some View {
        let trimmed = state.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let canSend = !trimmed.isEmpty

        return VStack(spacing: 0) {
            TextField(state.step.placeholder, text: $state.draft)
                .textFieldStyle(.plain)
                .font(.system(size: 14.5))
                .foregroundStyle(BrianTheme.ink)
                .focused($inputFocused)
                .onSubmit {
                    if canSend {
                        state.submitDraft()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 10)

            HStack(spacing: 8) {
                if state.step.isOptional {
                    Button {
                        state.skipCurrentStep()
                        inputFocused = true
                    } label: {
                        Text("Skip")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(BrianTheme.secondaryInk)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(BrianTheme.surface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button {
                    state.submitDraft()
                    inputFocused = true
                } label: {
                    BrianIcon(kind: .arrowUp, size: 13, strokeWidth: 2.0)
                        .foregroundStyle(canSend ? BrianTheme.onAccent : BrianTheme.secondaryInk.opacity(0.45))
                        .frame(width: 28, height: 28)
                        .background(
                            canSend ? BrianTheme.accent : BrianTheme.surface,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel("Send")
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(BrianTheme.border, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.06), radius: 12, y: 4)
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.18)) {
                if let last = state.messages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }
}
#endif
