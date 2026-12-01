#if os(macOS)
import AppKit
import BrianClient
import SwiftUI

private enum WorkspaceDestination: Equatable {
    case chat
    case goals
    case integrations
    case section(AgentSection)
}

struct ContentView: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject private var blobStore = BrianBlobStore.shared
    @EnvironmentObject private var quickChat: QuickChatController
    @Environment(\.openWindow) private var openWindow
    @State private var showsSidebar = true
    @State private var destination: WorkspaceDestination = .chat
    @State private var brianTabMode: BrianHomeTab = BrianHomeTabPersistence.resolveInitialTab()
    @State private var selectedPin: HomePin?
    @State private var showsConnectionPopover = false
    @State private var showsBlobPicker = false
    @State private var showsStderrPopover = false
    @State private var showsNewProjectSheet = false
    @EnvironmentObject private var updates: UpdateController
    @FocusState private var composerFocused: Bool
    @AppStorage(AppearancePreference.solidKey) private var solidWindow = false
    @AppStorage(AppearancePreference.transparencyKey) private var transparency = AppearancePreference.defaultTransparency
    @AppStorage(AppearancePreference.blurKey) private var blur = AppearancePreference.defaultBlur

    var body: some View {
        ZStack {
            switch model.launchStep {
            case .welcome:
                WelcomeView {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) {
                        model.continueFromWelcome()
                    }
                }
                .transition(.asymmetric(
                    insertion: .opacity,
                    removal: .opacity.combined(with: .scale(scale: 0.97))
                ))
            case .setup:
                SetupView(model: model)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .move(edge: .trailing)),
                        removal: .opacity.combined(with: .scale(scale: 0.97))
                    ))
            case .ready:
                if model.needsConversationalSetup {
                    ConversationalSetupView(model: model)
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                } else {
                    workspace
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                }
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.88), value: model.launchStep)
        .animation(.spring(response: 0.36, dampingFraction: 0.88), value: model.needsConversationalSetup)
        .frame(minWidth: 820, minHeight: 560)
        .tint(BrianTheme.accent)
        .background(WindowTransparency(solid: solidWindow, blur: appliedBlur))
        .clearWindowContainer()
        .onAppear {
            NewSpiritFont.registerBundledFonts()
            model.connectIfNeeded()
            quickChat.openMainWindow = {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
            quickChat.start()
            updates.checkOnLaunch()
            if model.launchStep == .ready {
                composerFocused = true
            }
        }
        .sheet(isPresented: showsUpdatePrompt) {
            UpdatePromptView(controller: updates)
        }
        .sheet(isPresented: $showsNewProjectSheet) {
            NewProjectSheet { name, folderURL in
                model.createProject(name: name, directoryURL: folderURL)
                destination = .chat
                composerFocused = true
            }
        }
        .alert(UpdatePromptCopy.upToDateTitle, isPresented: showsUpToDate) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(UpdatePromptCopy.upToDateMessage(version: updates.currentVersion.version))
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            let resolved = BrianHomeTabPersistence.resolveInitialTab()
            if resolved != brianTabMode {
                brianTabMode = resolved
            }
            BrianHomeTabPersistence.recordActivity()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
            BrianHomeTabPersistence.recordActivity()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            BrianHomeTabPersistence.recordActivity()
            model.stop()
        }
        .onChange(of: brianTabMode) { _, newMode in
            BrianHomeTabPersistence.recordSelection(newMode)
        }
        .onChange(of: model.snapshot.phase) { oldPhase, newPhase in
            if oldPhase == .streaming && newPhase == .ready && model.hasRpc {
                model.refreshSurface()
            }
        }
    }

    private var showsUpToDate: Binding<Bool> {
        Binding(
            get: { updates.showsUpToDate },
            set: { updates.showsUpToDate = $0 }
        )
    }

    private var showsUpdatePrompt: Binding<Bool> {
        Binding(
            get: { updates.showsPrompt },
            set: { updates.showsPrompt = $0 }
        )
    }

    private var brianBlobState: BrianBlobState {
        if model.home.isDreaming { return .dreaming }
        if model.snapshot.phase == .streaming { return .thinking }
        if quickChat.voice.isListening { return .listening }
        return .idle
    }

    private var appliedBlur: CGFloat {
        CGFloat(AppearancePreference.appliedBlur(solid: solidWindow, blur: blur))
    }

    // MARK: - Split Workspace (Frosted Sidebar + Crisp White Canvas)

    private var workspace: some View {
        HStack(spacing: 0) {
            if showsSidebar {
                sidebar
                    .frame(width: 228)
                    .transition(.move(edge: .leading).combined(with: .opacity))

                Rectangle()
                    .fill(BrianTheme.border)
                    .frame(width: 1)
                    .ignoresSafeArea()
            }

            mainCanvas
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(BrianTheme.canvas.ignoresSafeArea())
        }
    }

    // MARK: - Left Frosted Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top bar aligned with macOS traffic lights
            HStack(spacing: 6) {
                SubtleIconButton(icon: .sidebar, label: "Hide sidebar") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showsSidebar = false
                    }
                }
                Spacer()
                if quickChat.isEnabled {
                    SubtleIconButton(icon: .quickChat, label: "Quick chat") {
                        quickChat.show()
                    }
                }
            }
            .frame(height: 28)
            .padding(.leading, 76)
            .padding(.trailing, 10)
            .padding(.top, 2)
            .padding(.bottom, 10)

            // Primary continuous "Brian" personal stream
            Button {
                destination = .chat
                model.selectHome()
                composerFocused = true
            } label: {
                let homeActive = destination == .chat && model.activeProjectID == nil
                HStack(spacing: 9) {
                    BrianMark(size: 20, state: brianBlobState)
                    Text(blobStore.displayName)
                        .font(.system(size: 13.5, weight: homeActive ? .semibold : .medium))
                        .foregroundStyle(BrianTheme.ink)
                    Spacer()
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background {
                    if homeActive {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(BrianTheme.elevated)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(BrianTheme.border, lineWidth: 0.75)
                            )
                            .shadow(color: .black.opacity(0.04), radius: 3, y: 1)
                    } else {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(BrianTheme.hoverFill.opacity(0.6))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.bottom, 10)

            // Navigation items mapped to Brian's native features
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    SidebarNavRow(
                        title: "Memory",
                        icon: .memory,
                        selected: destination == .section(.memory)
                    ) { destination = .section(.memory) }

                    SidebarNavRow(
                        title: "Goals",
                        icon: .goals,
                        selected: destination == .goals
                    ) { destination = .goals }

                    SidebarNavRow(
                        title: "Routines",
                        icon: .routines,
                        selected: destination == .section(.routines)
                    ) { destination = .section(.routines) }

                    SidebarNavRow(
                        title: "Integrations",
                        icon: .integrations,
                        selected: destination == .integrations
                    ) { destination = .integrations }

                    // Focused Projects (each backed by its own folder + continuous session)
                    if model.settings?.mode != .remote {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Projects")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(BrianTheme.secondaryInk)
                                Spacer()
                                Button {
                                    showsNewProjectSheet = true
                                } label: {
                                    BrianIcon(kind: .plus, size: 12.5, strokeWidth: 1.8)
                                        .foregroundStyle(BrianTheme.secondaryInk)
                                        .frame(width: 22, height: 22)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("New project")
                                .accessibilityLabel("New project")
                            }
                            .padding(.leading, 10)
                            .padding(.trailing, 4)
                            .padding(.top, 16)
                            .padding(.bottom, 2)

                            if model.projects.isEmpty {
                                Button {
                                    showsNewProjectSheet = true
                                } label: {
                                    HStack(spacing: 8) {
                                        BrianIcon(kind: .folder, size: 13.5, strokeWidth: 1.55)
                                            .foregroundStyle(BrianTheme.secondaryInk)
                                        Text("Create a project…")
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(BrianTheme.secondaryInk)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            } else {
                                ForEach(model.projects) { project in
                                    SidebarProjectRow(
                                        project: project,
                                        selected: destination == .chat && model.activeProjectID == project.id,
                                        onSelect: {
                                            destination = .chat
                                            model.selectProject(project.id)
                                            composerFocused = true
                                        },
                                        onRename: { newName in
                                            model.renameProject(project.id, name: newName)
                                        },
                                        onReveal: {
                                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: project.directoryPath)])
                                        },
                                        onRemove: {
                                            model.removeProject(project.id)
                                        }
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }

            // Pinned sidebar footer (connection status + Quick Chat launcher)
            Rectangle()
                .fill(BrianTheme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                Button {
                    showsBlobPicker.toggle()
                } label: {
                    BrianMark(size: 24, state: brianBlobState)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Customize Brian's look")
                .accessibilityLabel("Customize Brian")
                .popover(isPresented: $showsBlobPicker, arrowEdge: .top) {
                    BrianBlobPickerView()
                }

                Button {
                    showsConnectionPopover.toggle()
                } label: {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(blobStore.displayName)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(BrianTheme.ink)
                                Circle()
                                    .fill(statusColor)
                                    .frame(width: 6, height: 6)
                            }
                            Text(model.settings?.mode == .remote ? (model.isUsingRemoteRpc ? "Remote RPC" : "Remote") : "Local RPC")
                                .font(.system(size: 11))
                                .foregroundStyle(BrianTheme.secondaryInk)
                        }
                        BrianIcon(kind: .chevronDown, size: 11, strokeWidth: 1.75)
                            .foregroundStyle(BrianTheme.secondaryInk)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showsConnectionPopover, arrowEdge: .top) {
                    connectionPopover
                }

                Spacer()

                if quickChat.isEnabled {
                    SubtleIconButton(icon: .windowFloat, label: "Open Quick chat") {
                        quickChat.show()
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .ignoresSafeArea(.container, edges: .top)
        .background {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Rectangle().fill(BrianTheme.sidebarTint)
            }
            .ignoresSafeArea()
        }
    }

    private var hasConversation: Bool {
        !model.snapshot.messages.isEmpty || !(model.snapshot.sessionName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    private var conversationTitle: String {
        if let name = model.snapshot.sessionName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        if let firstUser = model.snapshot.messages.first(where: { $0.role == .user }) {
            return firstUser.text
        }
        return "New chat"
    }

    // MARK: - Main Canvas

    @ViewBuilder
    private var mainCanvas: some View {
        VStack(spacing: 0) {
            if !showsSidebar || destination != .chat || model.activeProjectID == nil || !model.snapshot.messages.isEmpty {
                canvasTopBar
            }

            switch destination {
            case .chat:
                if model.activeProjectID == nil && brianTabMode == .board {
                    HomePinboardView(
                        model: model,
                        pinboard: model.home,
                        goals: model.goals,
                        workbench: model.workbench,
                        selectedPin: $selectedPin,
                        onOpenGoals: { destination = .goals },
                        onOpenRoutines: { destination = .section(.routines) }
                    )
                    bottomComposerArea
                } else if model.snapshot.messages.isEmpty {
                    emptyHome
                } else {
                    transcript
                    bottomComposerArea
                }
            case .goals:
                GoalsPage(
                    model: model,
                    goals: model.goals,
                    onWorkOnGoal: { goal in
                        destination = .chat
                        brianTabMode = .chat
                        var prompt = "Let's work on this goal: \(goal.title)"
                        if !goal.notes.isEmpty {
                            prompt += "\n\nContext: \(goal.notes)"
                        }
                        let remaining = goal.steps.filter { !$0.done }.map(\.title)
                        if !remaining.isEmpty {
                            prompt += "\n\nRemaining steps:\n" + remaining.map { "- \($0)" }.joined(separator: "\n")
                        }
                        _ = model.send(prompt)
                        composerFocused = true
                    }
                )
            case .integrations:
                IntegrationsPage(model: model, workbench: model.workbench)
            case .section(let section):
                AgentSectionPage(model: model, workbench: model.workbench, section: section)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: destination)
        .animation(.easeInOut(duration: 0.2), value: brianTabMode)
    }

    private var canvasTopBar: some View {
        HStack(spacing: 8) {
            if !showsSidebar {
                SubtleIconButton(icon: .sidebar, label: "Show sidebar") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showsSidebar = true
                    }
                }
            }

            if destination == .chat && model.activeProjectID == nil {
                BrianSegmentedControl(
                    options: BrianHomeTab.allCases,
                    label: { $0.rawValue },
                    selection: $brianTabMode
                )
            } else if destination == .chat && !model.snapshot.messages.isEmpty {
                Text(sessionTitle)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(BrianTheme.ink)
                    .lineLimit(1)
            }

            Spacer()
        }
        .padding(.leading, showsSidebar ? 20 : 78)
        .padding(.trailing, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    // MARK: - Connection Popover

    private var connectionPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                Text(model.snapshot.statusLine)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(BrianTheme.ink)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(model.settings?.mode == .remote ? "Server" : "Executable")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                Text(model.settings?.mode == .remote ? model.remoteAddress : model.executablePath)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(BrianTheme.ink)
                    .textSelection(.enabled)
                    .lineLimit(2)
            }

            if model.settings?.mode != .remote {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Working directory")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(BrianTheme.secondaryInk)
                    Text(model.workingDirectoryPath)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(BrianTheme.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Divider()

            HStack(spacing: 8) {
                Button("Reconnect") {
                    showsConnectionPopover = false
                    model.reconnect()
                }
                .disabled(model.isBusy)

                Button("Change connection") {
                    showsConnectionPopover = false
                    model.changeConnection()
                }
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 300)
    }

    // MARK: - Centered Empty Home

    private var emptyHome: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 40)

            VStack(spacing: 24) {
                if let project = model.activeProject {
                    VStack(spacing: 6) {
                        HStack(spacing: 10) {
                            BrianIcon(kind: .folder, size: 22, strokeWidth: 1.65)
                                .foregroundStyle(BrianTheme.ink)
                            Text(project.name)
                                .font(NewSpiritFont.font(size: 32))
                                .foregroundStyle(BrianTheme.ink)
                        }
                        Text(project.directoryPath)
                            .font(.system(size: 12))
                            .foregroundStyle(BrianTheme.secondaryInk)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                } else {
                    HStack(spacing: 12) {
                        BrianMark(size: 32)
                        Text(greetingText)
                            .font(NewSpiritFont.font(size: 32))
                            .foregroundStyle(BrianTheme.ink)
                    }
                }

                VStack(spacing: 10) {
                    if !model.snapshot.pendingDialogs.isEmpty {
                        DialogBar(dialogs: model.snapshot.pendingDialogs) { dialog, confirmed, value in
                            model.answerDialog(id: dialog.id, confirmed: confirmed, value: value)
                        }
                    }
                    slashPopover
                    composerCard(placeholder: "How can I help you today?")
                    composerFooterRow
                    if let hint = emptyStatusHint {
                        HStack(spacing: 8) {
                            Text(hint)
                                .font(.system(size: 12.5))
                                .foregroundStyle(BrianTheme.secondaryInk)
                            if case .failed = model.snapshot.phase {
                                Button("Reconnect") { model.reconnect() }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(BrianTheme.ink)
                            } else if case .exited = model.snapshot.phase {
                                Button("Reconnect") { model.reconnect() }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(BrianTheme.ink)
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                .frame(maxWidth: 640)
            }
            .padding(.horizontal, 36)

            Spacer(minLength: 72)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Centered Transcript

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    ForEach(Array(model.snapshot.messages.enumerated()), id: \.element.id) { index, message in
                        MessageRow(
                            message: message,
                            forkEntryID: forkEntryID(forMessageAt: index),
                            canFork: model.snapshot.canSend && model.hasRpc,
                            onFork: { entryID in
                                model.forkSession(entryID: entryID)
                            }
                        )
                        .id(message.id)
                    }
                }
                .frame(maxWidth: 680, alignment: .leading)
                .padding(.horizontal, 32)
                .padding(.top, 16)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: scrollToken) { _, _ in
                guard let last = model.snapshot.messages.last else { return }
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }

    private var bottomComposerArea: some View {
        VStack(spacing: 8) {
            if !model.snapshot.pendingDialogs.isEmpty {
                DialogBar(dialogs: model.snapshot.pendingDialogs) { dialog, confirmed, value in
                    model.answerDialog(id: dialog.id, confirmed: confirmed, value: value)
                }
            }
            slashPopover
            composerCard(placeholder: "Reply to Brian…")
            composerFooterRow
        }
        .frame(maxWidth: 680)
        .padding(.horizontal, 32)
        .padding(.top, 6)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Slash Suggestions

    private var slashMatches: [SlashCommand] {
        guard model.hasRpc else { return [] }
        return SlashSuggestions.matches(for: model.prompt, in: model.snapshot.commands)
    }

    @ViewBuilder
    private var slashPopover: some View {
        let matches = slashMatches
        if !matches.isEmpty {
            VStack(spacing: 2) {
                ForEach(matches) { command in
                    SlashRowButton(command: command) {
                        model.insertCommand(command.name)
                        composerFocused = true
                    }
                }
            }
            .padding(6)
            .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(BrianTheme.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.08), radius: 14, y: 4)
        }
    }

    // MARK: - Elevated Rounded Composer

    private func composerCard(placeholder: String) -> some View {
        let trimmed = model.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let isStreaming = model.snapshot.phase == .streaming
        let canSteer = isStreaming && model.supportsStreamingSteer
        let canSend = !trimmed.isEmpty && (model.snapshot.phase == .ready || canSteer)
        let activePlaceholder = canSteer ? "Send a follow-up while \(blobStore.displayName) works…" : placeholder
        return VStack(alignment: .leading, spacing: 10) {
            if let pin = selectedPin, destination == .chat, model.activeProjectID == nil {
                HStack(spacing: 6) {
                    BrianIcon(kind: .pin, size: 11, strokeWidth: 1.6)
                        .foregroundStyle(BrianTheme.secondaryInk)
                    Text("Replying to \(pin.title)")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(BrianTheme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button {
                        selectedPin = nil
                    } label: {
                        BrianIcon(kind: .close, size: 11, strokeWidth: 1.8)
                            .foregroundStyle(BrianTheme.secondaryInk)
                    }
                    .buttonStyle(.plain)
                    .help("Clear reply context")
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            TextField(
                selectedPin != nil && destination == .chat && model.activeProjectID == nil
                    ? "Reply to \(selectedPin!.title)…"
                    : activePlaceholder,
                text: $model.prompt,
                axis: .vertical
            )
                .textFieldStyle(.plain)
                .font(.system(size: 14.5))
                .foregroundStyle(BrianTheme.ink)
                .lineLimit(1...8)
                .focused($composerFocused)
                .disabled(model.snapshot.phase != .ready && !isStreaming)
                .onSubmit {
                    if canSend {
                        submitComposer()
                    }
                }
                .padding(.top, 2)

            HStack(spacing: 8) {
                if model.hasRpc {
                    SubtleIconButton(icon: .plus, label: "Slash commands") {
                        if !model.prompt.hasPrefix("/") {
                            model.prompt = "/"
                        }
                        composerFocused = true
                    }
                }

                if !model.snapshot.stderr.isEmpty {
                    Button {
                        showsStderrPopover.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            BrianIcon(kind: .info, size: 12, strokeWidth: 1.7)
                            Text("Logs")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(BrianTheme.secondaryInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(BrianTheme.hoverFill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showsStderrPopover, arrowEdge: .top) {
                        ScrollView {
                            Text(model.snapshot.stderr)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                        }
                        .frame(width: 440, height: 220)
                    }
                }

                Spacer()

                if quickChat.isEnabled && quickChat.voiceEnabled {
                    SubtleIconButton(icon: .mic, label: "Voice input (Quick chat)") {
                        quickChat.show()
                        quickChat.toggleMic()
                    }
                }

                if isStreaming {
                    Button {
                        model.abort()
                    } label: {
                        BrianIcon(kind: .stop, size: 12.5, strokeWidth: 1.7)
                            .foregroundStyle(BrianTheme.ink)
                            .frame(width: 30, height: 30)
                            .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(BrianTheme.border, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Stop generating")
                    .accessibilityLabel("Stop")
                }

                Button {
                    submitComposer()
                } label: {
                    BrianIcon(kind: .arrowUp, size: 14.5, strokeWidth: 2.0)
                        .foregroundStyle(BrianTheme.onAccent)
                        .frame(width: 30, height: 30)
                        .background(
                            canSend ? BrianTheme.accent : BrianTheme.accent.opacity(0.26),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .keyboardShortcut(.return, modifiers: [.command])
                .help(isStreaming ? "Send while working (⌘↩)" : "Send (⌘↩)")
                .accessibilityLabel(isStreaming ? "Send while working" : "Send")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(composerFocused ? BrianTheme.borderStrong : BrianTheme.border, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.05), radius: 14, y: 4)
    }

    private func submitComposer() {
        let trimmed = model.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard model.snapshot.phase == .ready || (model.snapshot.phase == .streaming && model.supportsStreamingSteer) else { return }
        if let pin = selectedPin, destination == .chat, model.activeProjectID == nil {
            let bodyPart = pin.body.isEmpty ? "" : "\n\(pin.body)"
            let composed = "[Replying to \(pin.kind.rawValue): \(pin.title)\(bodyPart)]\n\n\(trimmed)"
            model.prompt = ""
            selectedPin = nil
            brianTabMode = .chat
            _ = model.send(composed)
        } else {
            brianTabMode = .chat
            model.send()
        }
    }

    /// Subtle metadata row directly below the composer (folder on left, model + mode on right).
    private var composerFooterRow: some View {
        HStack(spacing: 12) {
            Menu {
                Button("Choose folder…") {
                    chooseComposerFolder()
                }
                if let activeFolder = activeComposerFolder {
                    Divider()
                    Text(activeFolder.path)
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([activeFolder])
                    }
                    if model.settings?.mode == .remote {
                        Button("Stop sharing folder") {
                            model.stopSharingLocalFolder()
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    BrianIcon(kind: .folder, size: 12.5, strokeWidth: 1.65)
                        .foregroundStyle(model.sharedLocalFolder != nil && model.settings?.mode == .remote ? BrianTheme.accent : BrianTheme.secondaryInk)
                    Text(folderDisplayName)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(BrianTheme.ink.opacity(0.85))
                        .lineLimit(1)
                    BrianIcon(kind: .chevronDown, size: 11, strokeWidth: 1.75)
                        .foregroundStyle(BrianTheme.secondaryInk)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()

            Spacer()

            modelPicker

            Button {
                showsConnectionPopover = true
            } label: {
                Text(model.settings?.mode == .remote ? "Remote" : "Local")
                    .font(.system(size: 12.5))
                    .foregroundStyle(BrianTheme.secondaryInk)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
    }

    @ViewBuilder
    private var modelPicker: some View {
        let label = shortModelLabel
        if model.hasRpc && !model.snapshot.models.isEmpty {
            Menu {
                ForEach(model.snapshot.models) { choice in
                    Button {
                        model.useModel(provider: choice.provider, modelID: choice.modelID)
                    } label: {
                        Text(choice.name.isEmpty ? choice.modelID : choice.name)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(label)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(BrianTheme.ink.opacity(0.85))
                        .lineLimit(1)
                    BrianIcon(kind: .chevronDown, size: 11, strokeWidth: 1.75)
                        .foregroundStyle(BrianTheme.secondaryInk)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
        } else if !label.isEmpty {
            Text(label)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(BrianTheme.ink.opacity(0.85))
                .lineLimit(1)
        }
    }

    // MARK: - Helpers

    private var activeComposerFolder: URL? {
        if model.settings?.mode == .remote {
            return model.sharedLocalFolder
        }
        let path = model.workingDirectoryPath
        return path.isEmpty ? nil : URL(fileURLWithPath: path)
    }

    private var folderDisplayName: String {
        if model.settings?.mode == .remote {
            if let shared = model.sharedLocalFolder {
                let last = shared.lastPathComponent
                return last.isEmpty ? shared.path : last
            }
            return "Share folder"
        }
        let path = model.workingDirectoryPath
        guard !path.isEmpty else { return "Choose folder" }
        let last = URL(fileURLWithPath: path).lastPathComponent
        return last.isEmpty ? path : last
    }

    private func chooseComposerFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = model.settings?.mode == .remote ? "Share" : "Choose"
        panel.message = model.settings?.mode == .remote
            ? "Pick a folder on this Mac to share with your remote Brian."
            : "Pick a folder for Brian to work in."
        if panel.runModal() == .OK, let url = panel.url {
            model.pickLocalFolder(url)
        }
    }

    private func forkEntryID(forMessageAt index: Int) -> String? {
        let messages = model.snapshot.messages
        guard index < messages.count, messages[index].role == .assistant else { return nil }
        let points = model.snapshot.forkPoints
        guard !points.isEmpty else { return nil }
        let priorUsers = messages[..<index].filter { $0.role == .user }
        guard let userMsg = priorUsers.last else { return points.last?.entryID }
        let userTurnIndex = priorUsers.count - 1
        let trimmed = userMsg.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if userTurnIndex < points.count,
           points[userTurnIndex].text.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed {
            return points[userTurnIndex].entryID
        }
        let occurrence = priorUsers.filter { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed }.count - 1
        let matchingPoints = points.filter { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed }
        if occurrence >= 0 && occurrence < matchingPoints.count {
            return matchingPoints[occurrence].entryID
        }
        if userTurnIndex < points.count {
            return points[userTurnIndex].entryID
        }
        return points.last?.entryID
    }

    private var sessionTitle: String {
        if let project = model.activeProject {
            return project.name
        }
        return conversationTitle
    }

    private var shortModelLabel: String {
        guard let raw = model.snapshot.modelLabel, !raw.isEmpty else { return "" }
        if let slash = raw.lastIndex(of: "/") {
            return String(raw[raw.index(after: slash)...]).trimmingCharacters(in: .whitespaces)
        }
        return raw
    }

    private var greetingText: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let period: String
        switch hour {
        case 5..<12: period = "Good morning"
        case 12..<18: period = "Good afternoon"
        default: period = "Good evening"
        }
        let full = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        let first = full.split(separator: " ").first.map(String.init) ?? ""
        if first.isEmpty || first.lowercased() == "devin" || first.lowercased() == "user" {
            return period
        }
        return "\(period), \(first)"
    }

    private var emptyStatusHint: String? {
        switch model.snapshot.phase {
        case .idle, .launching:
            return model.settings?.mode == .remote ? "Connecting to brian serve…" : "Starting brian…"
        case .ready, .streaming:
            return nil
        case .failed(let message):
            return message
        case .exited:
            return "The brian process exited."
        }
    }

    private var statusColor: Color {
        switch model.snapshot.phase {
        case .idle, .launching:
            return Color(red: 0.85, green: 0.62, blue: 0.22)
        case .ready:
            return Color(red: 0.24, green: 0.64, blue: 0.36)
        case .streaming:
            return BrianTheme.ink
        case .failed, .exited:
            return Color(red: 0.82, green: 0.28, blue: 0.24)
        }
    }

    private var scrollToken: String {
        let last = model.snapshot.messages.last
        return "\(model.snapshot.messages.count)-\(last?.id.uuidString ?? "")-\(last?.text.count ?? 0)"
    }
}

// MARK: - Sidebar Rows

private struct SidebarNavRow: View {
    let title: String
    let icon: BrianIcon.Kind
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                BrianIcon(kind: icon, size: 15, strokeWidth: selected ? 1.8 : 1.6)
                    .foregroundStyle(selected ? BrianTheme.ink : BrianTheme.secondaryInk)
                    .frame(width: 20, height: 20)
                Text(title)
                    .font(.system(size: 13, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? BrianTheme.ink : BrianTheme.ink.opacity(0.84))
                Spacer()
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(BrianTheme.elevated)
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(BrianTheme.border, lineWidth: 0.75)
                        )
                        .shadow(color: .black.opacity(0.04), radius: 3, y: 1)
                } else if hovering {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(BrianTheme.hoverFill)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct SidebarProjectRow: View {
    let project: BrianProject
    let selected: Bool
    let onSelect: () -> Void
    let onRename: (String) -> Void
    let onReveal: () -> Void
    let onRemove: () -> Void

    @State private var hovering = false
    @State private var showsMenu = false
    @State private var isRenaming = false
    @State private var draftName = ""
    @FocusState private var renameFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            if isRenaming {
                TextField("Project name", text: $draftName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(BrianTheme.ink)
                    .focused($renameFocused)
                    .onSubmit { commitRename() }
                    .onExitCommand { isRenaming = false }
                    .padding(.vertical, 5)
                    .padding(.horizontal, 8)
                    .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(BrianTheme.borderStrong, lineWidth: 1)
                    )
            } else {
                Button(action: onSelect) {
                    let identity = BrianBlobStore.projectIdentity(for: project.id)
                    HStack(spacing: 9) {
                        BrianBlobView(
                            shape: identity.shape,
                            color: identity.color,
                            size: 18,
                            state: .idle,
                            animated: selected
                        )
                        Text(project.name)
                            .font(.system(size: 13, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? BrianTheme.ink : BrianTheme.ink.opacity(0.84))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    showsMenu.toggle()
                } label: {
                    BrianIcon(kind: .ellipsis, size: 14, strokeWidth: 1.7)
                        .foregroundStyle(BrianTheme.secondaryInk)
                        .frame(width: 22, height: 22)
                        .background(
                            showsMenu ? BrianTheme.hoverFill : .clear,
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(hovering || showsMenu ? 1 : 0)
                .allowsHitTesting(hovering || showsMenu)
                .help("Project options")
                .accessibilityLabel("Project options")
                .popover(isPresented: $showsMenu, arrowEdge: .trailing) {
                    VStack(alignment: .leading, spacing: 2) {
                        Button {
                            showsMenu = false
                            draftName = project.name
                            isRenaming = true
                            DispatchQueue.main.async { renameFocused = true }
                        } label: {
                            HStack(spacing: 8) {
                                BrianIcon(kind: .pencil, size: 13, strokeWidth: 1.65)
                                Text("Rename")
                                    .font(.system(size: 13))
                            }
                            .foregroundStyle(BrianTheme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            showsMenu = false
                            onReveal()
                        } label: {
                            HStack(spacing: 8) {
                                BrianIcon(kind: .folder, size: 13, strokeWidth: 1.65)
                                Text("Reveal folder")
                                    .font(.system(size: 13))
                            }
                            .foregroundStyle(BrianTheme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Divider().padding(.vertical, 2)

                        Button {
                            showsMenu = false
                            onRemove()
                        } label: {
                            HStack(spacing: 8) {
                                BrianIcon(kind: .close, size: 13, strokeWidth: 1.65)
                                Text("Remove")
                                    .font(.system(size: 13))
                            }
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(6)
                    .frame(width: 150)
                }
            }
        }
        .padding(.horizontal, isRenaming ? 2 : 9)
        .padding(.vertical, isRenaming ? 1 : 6)
        .background {
            if !isRenaming {
                if selected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(BrianTheme.elevated)
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(BrianTheme.border, lineWidth: 0.75)
                        )
                        .shadow(color: .black.opacity(0.04), radius: 3, y: 1)
                } else if hovering {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(BrianTheme.hoverFill)
                }
            }
        }
        .onHover { hovering = $0 }
    }

    private func commitRename() {
        let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        isRenaming = false
        guard !trimmed.isEmpty, trimmed != project.name else { return }
        onRename(trimmed)
    }
}

private struct NewProjectSheet: View {
    let onCreate: (String, URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var folderURL: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New project")
                .font(NewSpiritFont.font(size: 22))
                .foregroundStyle(BrianTheme.ink)

            Text("Creates a focused Brian session bound to a folder and its .brian context alongside your global memory.")
                .font(.system(size: 12.5))
                .foregroundStyle(BrianTheme.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                Text("Folder")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                HStack(spacing: 8) {
                    Text(folderURL?.path ?? "Choose a folder…")
                        .font(.system(size: 12.5))
                        .foregroundStyle(folderURL == nil ? BrianTheme.secondaryInk : BrianTheme.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(BrianTheme.border, lineWidth: 1)
                        )
                    BrianSecondaryButton(title: "Browse", icon: .folder) {
                        chooseFolder()
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Name")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                BrianField(placeholder: "Project name", text: $name)
            }

            HStack {
                Spacer()
                BrianSecondaryButton(title: "Cancel") { dismiss() }
                BrianPrimaryButton(title: "Create project", disabled: folderURL == nil) {
                    guard let folderURL else { return }
                    onCreate(name, folderURL)
                    dismiss()
                }
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 420)
        .background(BrianTheme.canvas)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            folderURL = url
            if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                name = url.lastPathComponent
            }
        }
    }
}

private struct SidebarConversationRow: View {
    let title: String
    let selected: Bool
    let canModify: Bool
    let onSelect: () -> Void
    let onRename: (String) -> Void
    let onClone: () -> Void

    @State private var hovering = false
    @State private var showsMenu = false
    @State private var isRenaming = false
    @State private var draftName = ""
    @FocusState private var renameFocused: Bool

    var body: some View {
        HStack(spacing: 4) {
            if isRenaming {
                TextField("Rename chat", text: $draftName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(BrianTheme.ink)
                    .focused($renameFocused)
                    .onSubmit { commitRename() }
                    .onExitCommand { isRenaming = false }
                    .padding(.vertical, 5)
                    .padding(.horizontal, 8)
                    .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(BrianTheme.borderStrong, lineWidth: 1)
                    )
            } else {
                Button(action: onSelect) {
                    Text(title)
                        .font(.system(size: 13, weight: selected ? .medium : .regular))
                        .foregroundStyle(BrianTheme.ink.opacity(selected ? 1.0 : 0.85))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if canModify {
                    Button {
                        showsMenu.toggle()
                    } label: {
                        BrianIcon(kind: .ellipsis, size: 14, strokeWidth: 1.7)
                            .foregroundStyle(BrianTheme.secondaryInk)
                            .frame(width: 22, height: 22)
                            .background(
                                showsMenu ? BrianTheme.hoverFill : .clear,
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .opacity(hovering || showsMenu ? 1 : 0)
                    .allowsHitTesting(hovering || showsMenu)
                    .help("Conversation options")
                    .accessibilityLabel("Conversation options")
                    .popover(isPresented: $showsMenu, arrowEdge: .trailing) {
                        VStack(alignment: .leading, spacing: 2) {
                            Button {
                                showsMenu = false
                                draftName = title
                                isRenaming = true
                                DispatchQueue.main.async { renameFocused = true }
                            } label: {
                                HStack(spacing: 8) {
                                    BrianIcon(kind: .pencil, size: 13, strokeWidth: 1.65)
                                    Text("Rename")
                                        .font(.system(size: 13))
                                }
                                .foregroundStyle(BrianTheme.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                showsMenu = false
                                onClone()
                            } label: {
                                HStack(spacing: 8) {
                                    BrianIcon(kind: .copy, size: 13, strokeWidth: 1.65)
                                    Text("Clone")
                                        .font(.system(size: 13))
                                }
                                .foregroundStyle(BrianTheme.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(6)
                        .frame(width: 140)
                    }
                }
            }
        }
        .padding(.horizontal, isRenaming ? 2 : 9)
        .padding(.vertical, isRenaming ? 1 : 6)
        .background {
            if !isRenaming {
                if selected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(BrianTheme.selectedFill)
                } else if hovering {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(BrianTheme.hoverFill)
                }
            }
        }
        .onHover { hovering = $0 }
        .contextMenu {
            if canModify {
                Button("Rename") {
                    draftName = title
                    isRenaming = true
                    DispatchQueue.main.async { renameFocused = true }
                }
                Button("Clone") { onClone() }
            }
        }
    }

    private func commitRename() {
        let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        isRenaming = false
        guard !trimmed.isEmpty, trimmed != title else { return }
        onRename(trimmed)
    }
}

// MARK: - Message Row

private struct MessageRow: View {
    let message: ChatMessage
    let forkEntryID: String?
    let canFork: Bool
    let onFork: (String) -> Void
    @State private var copied = false

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 88)
                Text(message.text)
                    .font(.system(size: 14.5))
                    .foregroundStyle(BrianTheme.ink)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 10)
                    .background(BrianTheme.userBubble, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

        case .assistant:
            VStack(alignment: .leading, spacing: 10) {
                MarkdownText(
                    text: message.isComplete ? message.text : message.text + "▍",
                    fontSize: 14.5
                )

                if message.isComplete && !message.text.isEmpty {
                    HStack(spacing: 4) {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(message.text, forType: .string)
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                                copied = false
                            }
                        } label: {
                            BrianIcon(kind: copied ? .check : .copy, size: 13.5, strokeWidth: 1.65)
                                .foregroundStyle(BrianTheme.secondaryInk)
                                .frame(width: 26, height: 26)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Copy reply")
                        .accessibilityLabel("Copy reply")

                        if let forkEntryID, canFork {
                            Button {
                                onFork(forkEntryID)
                            } label: {
                                BrianIcon(kind: .fork, size: 13.5, strokeWidth: 1.65)
                                    .foregroundStyle(BrianTheme.secondaryInk)
                                    .frame(width: 26, height: 26)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Fork from this message")
                            .accessibilityLabel("Fork from this message")
                        }
                        Spacer()
                    }
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

        case .status:
            HStack(spacing: 8) {
                Circle()
                    .fill(BrianTheme.secondaryInk.opacity(0.45))
                    .frame(width: 5, height: 5)
                Text(message.text)
                    .font(.system(size: 12.5))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct SlashRowButton: View {
    let command: SlashCommand
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text("/\(command.name)")
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(BrianTheme.ink)
                if !command.detail.isEmpty {
                    Text(command.detail)
                        .font(.system(size: 12.5))
                        .foregroundStyle(BrianTheme.secondaryInk)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(hovering ? BrianTheme.hoverFill : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
#endif
