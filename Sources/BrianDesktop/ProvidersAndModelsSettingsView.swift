#if os(macOS)
import AppKit
import BrianClient
import SwiftUI

struct ProvidersAndModelsSettingsView: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject private var workbench: AgentWorkbench
    @StateObject private var authState = ConversationalSetupState()

    @State private var providers: [RemoteAuthProvider] = []
    @State private var isLoadingProviders = false
    @State private var providerStatusError: String?
    @State private var removingProviderID: String?
    @State private var authAnswer = ""
    @State private var showAllProviders = false

    @State private var modelSearch = ""
    @State private var customProvider = ""
    @State private var customModelID = ""
    @State private var selectedThinking = ""

    init(model: DesktopModel) {
        self.model = model
        self._workbench = ObservedObject(wrappedValue: model.workbench)
    }

    private var isRemote: Bool {
        model.settings?.mode == .remote && workbench.remoteEndpoint != nil
    }

    private var connectedProviders: [RemoteAuthProvider] {
        providers.filter(\.connected)
    }

    private var availableToAddProviders: [RemoteAuthProvider] {
        providers.filter { !$0.connected }
    }

    private var filteredModels: [ModelChoice] {
        let q = modelSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return model.snapshot.models }
        return model.snapshot.models.filter {
            $0.id.lowercased().contains(q)
                || $0.name.lowercased().contains(q)
                || $0.provider.lowercased().contains(q)
                || $0.modelID.lowercased().contains(q)
        }
    }

    var body: some View {
        Form {
            providersSection
            modelsSection
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 520)
        .onAppear {
            selectedThinking = model.snapshot.thinkingLevel ?? ""
            loadProviders()
            if !workbench.busy {
                workbench.reload(
                    executablePath: model.executablePath,
                    workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath)
                )
            }
        }
        .onChange(of: authState.connectedProviders) { _, _ in
            loadProviders()
            model.refreshSurface()
        }
    }

    // MARK: - Providers Section

    private var providersSection: some View {
        Section {
            if isLoadingProviders && providers.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading providers…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if !connectedProviders.isEmpty {
                ForEach(connectedProviders) { provider in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 7, height: 7)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(provider.name)
                                .font(.body.weight(.medium))
                            Text(provider.id)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if provider.methods.contains("oauth") {
                            Button("Re-auth") {
                                startLogin(provider: provider.id, method: "oauth")
                            }
                            .controlSize(.small)
                        }
                        Button("Remove", role: .destructive) {
                            removeProvider(provider.id)
                        }
                        .controlSize(.small)
                        .disabled(removingProviderID == provider.id)
                    }
                }
            } else if !isRemote && !localProviderRows.isEmpty {
                ForEach(localProviderRows) { auth in
                    let isConnected = auth.status.lowercased() == "ok" || auth.status.lowercased() == "valid" || auth.status.lowercased() == "authenticated"
                    HStack(spacing: 10) {
                        Circle()
                            .fill(isConnected ? Color.green : Color.secondary.opacity(0.4))
                            .frame(width: 7, height: 7)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(auth.provider)
                                .font(.body.weight(.medium))
                            Text(isConnected ? "Connected" : (auth.reason ?? auth.status))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if isConnected {
                            Button("Remove", role: .destructive) {
                                removeProvider(auth.provider)
                            }
                            .controlSize(.small)
                            .disabled(removingProviderID == auth.provider)
                        }
                    }
                }
            } else {
                Text("No AI providers connected yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Button("Add Grok (xAI)") {
                    startLogin(provider: "xai", method: "oauth")
                }
                .controlSize(.small)
                Button("Add ChatGPT Codex") {
                    startLogin(provider: "openai-codex", method: "oauth")
                }
                .controlSize(.small)
                if !availableToAddProviders.isEmpty {
                    Button(showAllProviders ? "Hide providers" : "All providers (\(availableToAddProviders.count))") {
                        withAnimation(.easeOut(duration: 0.15)) {
                            showAllProviders.toggle()
                        }
                    }
                    .controlSize(.small)
                } else if !isRemote {
                    Button("Other provider / API key") {
                        authState.startProviderSignIn(nil, model: model)
                    }
                    .controlSize(.small)
                }
                Spacer()
                Button {
                    loadProviders()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh providers")
            }

            if showAllProviders && !availableToAddProviders.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(availableToAddProviders) { provider in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(provider.name)
                                        .font(.callout.weight(.medium))
                                    Text(provider.id)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if provider.methods.contains("oauth") {
                                    Button("Sign in") {
                                        startLogin(provider: provider.id, method: "oauth")
                                    }
                                    .controlSize(.mini)
                                }
                                if provider.methods.contains("api_key") {
                                    Button("API key") {
                                        startLogin(provider: provider.id, method: "api_key")
                                    }
                                    .controlSize(.mini)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 150)
            }

            if authState.isStartingRemoteLogin {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Starting sign-in…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let login = authState.activeRemoteLogin {
                activeLoginCard(login)
            }

            if let err = providerStatusError ?? authState.providerError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("AI Providers")
        } footer: {
            Text("Add, re-authenticate, or remove AI providers. Changes apply immediately to your Brian host.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func activeLoginCard(_ login: RemoteAuthLoginState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Signing in to \(login.provider)")
                    .font(.callout.weight(.semibold))
                Spacer()
                Button("Cancel") {
                    authAnswer = ""
                    authState.cancelRemoteLogin(model: model)
                }
                .controlSize(.mini)
            }

            ForEach(Array(login.events.enumerated()), id: \.offset) { _, event in
                if event.type == "device_code", let code = event.userCode {
                    HStack(spacing: 8) {
                        Text(code)
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                            .textSelection(.enabled)
                        Button("Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(code, forType: .string)
                        }
                        .controlSize(.small)
                        if let uri = event.verificationUri, let openURL = URL(string: uri) {
                            Button("Open browser") { NSWorkspace.shared.open(openURL) }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        }
                    }
                } else if event.type == "auth_url", let raw = event.url, let openURL = URL(string: raw) {
                    Button("Open sign-in link") { NSWorkspace.shared.open(openURL) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                } else if let msg = event.message, !msg.isEmpty {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let prompt = login.pendingPrompt {
                Text(prompt.message)
                    .font(.caption.weight(.medium))
                if prompt.type == "select", let options = prompt.options {
                    HStack(spacing: 6) {
                        ForEach(options) { option in
                            Button(option.label) {
                                authState.submitRemotePromptAnswer(option.id, model: model)
                            }
                            .controlSize(.small)
                        }
                    }
                } else {
                    HStack(spacing: 6) {
                        if prompt.type == "secret" {
                            SecureField(prompt.placeholder ?? "Paste key or code…", text: $authAnswer)
                                .textFieldStyle(.roundedBorder)
                        } else {
                            TextField(prompt.placeholder ?? "Enter value…", text: $authAnswer)
                                .textFieldStyle(.roundedBorder)
                        }
                        Button("Submit") {
                            let value = authAnswer
                            authAnswer = ""
                            authState.submitRemotePromptAnswer(value, model: model)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(authAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .onChange(of: login.pendingPrompt?.message) { _, _ in
            authAnswer = ""
        }
        .onDisappear {
            authAnswer = ""
        }
    }

    private var localProviderRows: [ProviderAuth] {
        var byID: [String: ProviderAuth] = [:]
        for auth in workbench.providers {
            byID[auth.provider] = auth
        }
        for modelOption in model.snapshot.models {
            if byID[modelOption.provider] == nil {
                byID[modelOption.provider] = ProviderAuth(provider: modelOption.provider, status: "ok", reason: nil, authType: nil)
            }
        }
        return byID.values.sorted { $0.provider.localizedCaseInsensitiveCompare($1.provider) == .orderedAscending }
    }

    // MARK: - Models Section

    private var modelsSection: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Active model")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(model.snapshot.modelLabel ?? "Not connected")
                        .font(.body.weight(.medium))
                }
                Spacer()
                if let saved = workbench.defaultModel, !saved.isEmpty {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Saved default")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(saved)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !model.snapshot.thinkingLevels.isEmpty {
                Picker("Thinking level", selection: $selectedThinking) {
                    ForEach(model.snapshot.thinkingLevels, id: \.self) { level in
                        Text(level.capitalized).tag(level)
                    }
                }
                .onChange(of: selectedThinking) { _, newValue in
                    guard !newValue.isEmpty, newValue != model.snapshot.thinkingLevel else { return }
                    model.useThinkingLevel(newValue)
                }
            }

            if !model.snapshot.models.isEmpty {
                TextField("Filter models…", text: $modelSearch)
                    .textFieldStyle(.roundedBorder)

                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(filteredModels.prefix(40)) { choice in
                            let isCurrent = model.snapshot.modelLabel?.contains(choice.modelID) == true
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 6) {
                                        Text(choice.name.isEmpty ? choice.modelID : choice.name)
                                            .font(.callout.weight(isCurrent ? .semibold : .regular))
                                            .lineLimit(1)
                                        if isCurrent {
                                            Text("Active")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(Color.accentColor)
                                        }
                                    }
                                    Text(choice.id)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button("Use") {
                                    model.useModel(provider: choice.provider, modelID: choice.modelID)
                                }
                                .controlSize(.mini)
                                .disabled(!model.snapshot.canSend)

                                Button("Set default") {
                                    saveDefaultModel(provider: choice.provider, modelID: choice.modelID)
                                }
                                .controlSize(.mini)
                                .disabled(workbench.busy)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                .frame(maxHeight: 160)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Custom model")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    TextField("provider (e.g. openrouter)", text: $customProvider)
                        .textFieldStyle(.roundedBorder)
                    TextField("model id", text: $customModelID)
                        .textFieldStyle(.roundedBorder)
                    Button("Use") {
                        model.useModel(provider: customProvider, modelID: customModelID)
                    }
                    .controlSize(.small)
                    .disabled(customProvider.isEmpty || customModelID.isEmpty || !model.snapshot.canSend)
                    Button("Default") {
                        saveDefaultModel(provider: customProvider, modelID: customModelID)
                    }
                    .controlSize(.small)
                    .disabled(customProvider.isEmpty || customModelID.isEmpty || workbench.busy)
                }
            }
        } header: {
            Text("Models")
        }
    }

    // MARK: - Actions

    private func loadProviders() {
        providerStatusError = nil
        guard let endpoint = workbench.remoteEndpoint, model.settings?.mode == .remote else {
            if !model.executablePath.isEmpty {
                workbench.reload(
                    executablePath: model.executablePath,
                    workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath)
                )
            }
            model.refreshSurface()
            return
        }
        isLoadingProviders = true
        Task {
            do {
                let list = try await ServeAuthClient(endpoint: endpoint).listProviders()
                await MainActor.run {
                    providers = list
                    isLoadingProviders = false
                }
            } catch {
                await MainActor.run {
                    providerStatusError = error.localizedDescription
                    isLoadingProviders = false
                }
            }
        }
    }

    private func startLogin(provider: String, method: String?) {
        providerStatusError = nil
        authAnswer = ""
        authState.startProviderSignIn(provider, method: method, model: model)
    }

    private func removeProvider(_ providerID: String) {
        providerStatusError = nil
        removingProviderID = providerID
        if let endpoint = workbench.remoteEndpoint, model.settings?.mode == .remote {
            Task {
                do {
                    try await ServeAuthClient(endpoint: endpoint).logout(provider: providerID)
                    await MainActor.run {
                        removingProviderID = nil
                        loadProviders()
                        model.refreshSurface()
                    }
                } catch {
                    await MainActor.run {
                        removingProviderID = nil
                        providerStatusError = error.localizedDescription
                    }
                }
            }
        } else {
            workbench.perform(
                .authLogout(provider: providerID),
                executablePath: model.executablePath,
                workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath)
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                removingProviderID = nil
                model.refreshSurface()
            }
        }
    }

    private func saveDefaultModel(provider: String, modelID: String) {
        let p = provider.trimmingCharacters(in: .whitespacesAndNewlines)
        let m = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty, !m.isEmpty else { return }
        workbench.perform(
            .modelSet(provider: p, modelID: m),
            executablePath: model.executablePath,
            workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath)
        )
        if model.snapshot.canSend {
            model.useModel(provider: p, modelID: m)
        }
    }
}
#endif
