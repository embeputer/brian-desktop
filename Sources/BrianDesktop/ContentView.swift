#if os(macOS)
import AppKit
import BrianClient
import SwiftUI

private enum WorkspaceDestination: Equatable {
    case chat
    case goals
    case integrations
    case vault
    case section(AgentSection)
}

struct ContentView: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject private var blobStore = BrianBlobStore.shared
    @EnvironmentObject private var quickChat: QuickChatController
    @Environment(\.openWindow) private var openWindow
    @State private var destination: WorkspaceDestination = .chat
    @State private var brianTabMode: BrianHomeTab = BrianHomeTabPersistence.resolveInitialTab()
    @State private var selectedPin: HomePin?
    @State private var showsConnectionPopover = false
    @State private var showsBlobPicker = false
    @State private var showsProjectsPopover = false
    @State private var showsComposerMenu = false
    @State private var showsTopBarSubBriansPopover = false
    @State private var showsStderrPopover = false
    @State private var showsNewProjectSheet = false
    @State private var attachments: [ComposerAttachment] = []
    @State private var attachmentNotice: String?
    @State private var showsReturnGreeting = true
    @State private var chatPullProgress: CGFloat = 0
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

            VaultApprovalOverlay(controller: model.vault)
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
            model.vault.shutdown()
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

    // MARK: - Full-Bleed Workspace (No Sidebar — Floating Icon Pill Navigation)

    private var workspace: some View {
        mainCanvas
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    BrianTheme.canvas
                    BrianAmbientGlow(state: brianBlobState)
                }
                .ignoresSafeArea()
            }
    }

    private var currentMood: BrianMood {
        BrianMood.current(for: brianBlobState)
    }

    /// Identity of the visible page, so switching tabs plays the page transition.
    private var pageKey: String {
        switch destination {
        case .chat:
            if model.activeProjectID == nil && brianTabMode == .board { return "board" }
            return "chat-\(model.activeProjectID?.uuidString ?? "home")"
        case .goals: return "goals"
        case .integrations: return "integrations"
        case .vault: return "vault"
        case .section(let section): return "section-\(section.rawValue)"
        }
    }

    // MARK: - Floating Navigation Pill

    private var floatingNavPill: some View {
        HStack(spacing: 2) {
            navPillBlobButton
            NavPillIconButton(
                icon: .memory,
                label: "Memory",
                selected: destination == .section(.memory),
                mood: currentMood
            ) { destination = .section(.memory) }
            NavPillIconButton(
                icon: .goals,
                label: "Goals",
                selected: destination == .goals,
                mood: currentMood
            ) { destination = .goals }
            NavPillIconButton(
                icon: .routines,
                label: "Routines",
                selected: destination == .section(.routines),
                mood: currentMood
            ) { destination = .section(.routines) }
            NavPillIconButton(
                icon: .integrations,
                label: "Integrations",
                selected: destination == .integrations,
                mood: currentMood
            ) { destination = .integrations }
            NavPillIconButton(
                icon: .vault,
                label: "Vault",
                selected: destination == .vault,
                mood: currentMood
            ) { destination = .vault }

            if model.settings?.mode != .remote {
                NavPillIconButton(
                    icon: .folder,
                    label: "Projects",
                    selected: destination == .chat && model.activeProjectID != nil,
                    mood: currentMood
                ) {
                    showsProjectsPopover.toggle()
                }
                .popover(isPresented: $showsProjectsPopover, arrowEdge: .top) {
                    projectsPopover
                }
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 44)
        .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(BrianTheme.border, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.06), radius: 14, y: 4)
        .shadow(color: currentMood.primary.opacity(0.12), radius: 18, y: 6)
    }

    private var navPillBlobButton: some View {
        let homeActive = destination == .chat && model.activeProjectID == nil
        return Button {
            destination = .chat
            model.selectHome()
            composerFocused = true
        } label: {
            BrianMark(size: 18, state: brianBlobState)
                .frame(width: 32, height: 32)
                .background {
                    if homeActive {
                        Circle()
                            .fill(currentMood.linear)
                            .opacity(0.24)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
                .animation(BrianMotion.select, value: homeActive)
                .contentShape(Circle())
        }
        .buttonStyle(BrianPressStyle())
        .help(blobStore.displayName)
        .accessibilityLabel(blobStore.displayName)
    }

    private var projectsPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Projects")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(BrianTheme.ink)
                Spacer()
                Button {
                    showsProjectsPopover = false
                    showsNewProjectSheet = true
                } label: {
                    HStack(spacing: 4) {
                        BrianIcon(kind: .plus, size: 11.5, strokeWidth: 1.9)
                        Text("New")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(BrianTheme.accent)
                }
                .buttonStyle(.plain)
            }

            if model.projects.isEmpty {
                Text("No projects yet. Create one to give Brian a dedicated folder and thread.")
                    .font(.system(size: 12))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(model.projects) { project in
                        SidebarProjectRow(
                            project: project,
                            selected: destination == .chat && model.activeProjectID == project.id,
                            onSelect: {
                                showsProjectsPopover = false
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
        .padding(12)
        .frame(width: 240)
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
            canvasTopBar

            ZStack {
                pageContent
                    .id(pageKey)
                    .transition(.brianPage)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(BrianMotion.page, value: pageKey)
    }

    /// One container (not a Group) so the page transition applies to the page as a
    /// whole, while in-page swaps like empty home → transcript just crossfade.
    private var pageContent: some View {
        ZStack {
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
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        bottomComposerArea(placeholder: selectedPin != nil ? "Reply to Brian…" : "Text Brian…")
                    }
                } else if model.snapshot.messages.isEmpty {
                    emptyHome
                } else {
                    transcript
                        .safeAreaInset(edge: .bottom, spacing: 0) {
                            bottomComposerArea(placeholder: "Text Brian…")
                        }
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
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    floatingPillFadeFooter
                }
            case .integrations:
                IntegrationsPage(model: model, workbench: model.workbench)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        floatingPillFadeFooter
                    }
            case .vault:
                VaultView(controller: model.vault)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        floatingPillFadeFooter
                    }
            case .section(let section):
                AgentSectionPage(model: model, workbench: model.workbench, section: section)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        floatingPillFadeFooter
                    }
            }
        }
        .animation(BrianMotion.page, value: model.snapshot.messages.isEmpty)
    }

    private var canvasTopBar: some View {
        ZStack {
            if destination == .chat && model.activeProjectID == nil {
                BrianSegmentedControl(
                    options: BrianHomeTab.allCases,
                    label: { $0.rawValue },
                    selection: $brianTabMode
                )
            } else if destination == .chat, let project = model.activeProject {
                HStack(spacing: 6) {
                    BrianIcon(kind: .folder, size: 13, strokeWidth: 1.65)
                        .foregroundStyle(BrianTheme.secondaryInk)
                    Text(project.name)
                        .font(BrianFont.ui(13, weight: .medium))
                        .foregroundStyle(BrianTheme.ink)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 8) {
                Spacer()

                if model.snapshot.activeSubBrianCount > 0 {
                    let activeCount = model.snapshot.activeSubBrianCount
                    Button {
                        showsTopBarSubBriansPopover.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            BrianMark(size: 13, state: .thinking)
                            Text(activeCount == 1 ? "1 Sub-Brian" : "\(activeCount) Sub-Brians")
                                .font(BrianFont.ui(11.5, weight: .semibold))
                                .foregroundStyle(BrianTheme.ink)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(BrianTheme.surface, in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(BrianTheme.border, lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Active Sub-Brians spawned by Brian")
                    .popover(isPresented: $showsTopBarSubBriansPopover, arrowEdge: .bottom) {
                        ActiveSubBriansPopoverView(runs: model.snapshot.subBrianRuns)
                    }
                }

                Button {
                    showsBlobPicker.toggle()
                } label: {
                    BrianMark(size: 22, state: brianBlobState)
                        .frame(width: 28, height: 28)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Customize Brian's look")
                .accessibilityLabel("Customize Brian")
                .popover(isPresented: $showsBlobPicker, arrowEdge: .bottom) {
                    BrianBlobPickerView()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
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

    // MARK: - Centered Empty Home (Greeting in Middle, Dock at Bottom)

    private var emptyHome: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 10) {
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
                            .font(BrianFont.ui(12))
                            .foregroundStyle(BrianTheme.secondaryInk)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                } else {
                    HStack(spacing: 12) {
                        BrianMark(size: 34, state: brianBlobState)
                            .background(BrianHalo(mood: currentMood, size: 38, pulsing: brianBlobState != .idle))
                        Text(greetingText)
                            .font(NewSpiritFont.font(size: 32))
                            .foregroundStyle(BrianTheme.ink)
                    }
                }

                if let hint = emptyStatusHint {
                    HStack(spacing: 8) {
                        Text(hint)
                            .font(BrianFont.ui(12.5))
                            .foregroundStyle(BrianTheme.secondaryInk)
                        if case .failed = model.snapshot.phase {
                            Button("Reconnect") { model.reconnect() }
                                .buttonStyle(.plain)
                                .font(BrianFont.ui(12.5, weight: .medium))
                                .foregroundStyle(BrianTheme.ink)
                        } else if case .exited = model.snapshot.phase {
                            Button("Reconnect") { model.reconnect() }
                                .buttonStyle(.plain)
                                .font(BrianFont.ui(12.5, weight: .medium))
                                .foregroundStyle(BrianTheme.ink)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 36)

            Spacer()

            bottomComposerArea(placeholder: "Text Brian…")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Centered Transcript

    /// Brian is working but hasn't produced any words yet.
    private var showsThinkingRow: Bool {
        guard model.snapshot.phase == .streaming else { return false }
        guard let last = model.snapshot.messages.last else { return true }
        switch last.role {
        case .user: return true
        case .assistant: return last.text.isEmpty
        case .status: return false
        }
    }

    private var isReturnGreetingActive: Bool {
        showsReturnGreeting && !model.snapshot.messages.isEmpty && model.snapshot.phase != .streaming
    }

    private func revealChatTranscript() {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
            showsReturnGreeting = false
            chatPullProgress = 0
        }
    }

    private var transcript: some View {
        let greetingActive = isReturnGreetingActive
        let revealAmount: CGFloat = greetingActive ? chatPullProgress : 1.0

        return ZStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        ForEach(Array(model.snapshot.messages.enumerated()), id: \.element.id) { index, message in
                            MessageRow(
                                message: message,
                                subBrianRun: message.subBrianRunID.flatMap { runID in
                                    model.snapshot.subBrianRuns.first { $0.id == runID }
                                },
                                forkEntryID: forkEntryID(forMessageAt: index),
                                canFork: model.snapshot.canSend && model.hasRpc,
                                onFork: { entryID in
                                    model.forkSession(entryID: entryID)
                                }
                            )
                            .id(message.id)
                        }

                        if showsThinkingRow {
                            BrianThinkingRow(name: blobStore.displayName)
                                .id("brian-thinking")
                                .transition(.opacity.combined(with: .offset(y: 8)))
                        }
                    }
                    .animation(BrianMotion.message, value: showsThinkingRow)
                    .frame(maxWidth: 680, alignment: .leading)
                    .padding(.horizontal, 32)
                    .padding(.top, 16)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity)
                }
                .opacity(Double(revealAmount))
                .scaleEffect(0.97 + (0.03 * revealAmount), anchor: .top)
                .offset(y: -36 * (1 - revealAmount))
                .allowsHitTesting(!greetingActive)
                .onAppear {
                    if let last = model.snapshot.messages.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
                .onChange(of: scrollToken) { _, _ in
                    guard let last = model.snapshot.messages.last else { return }
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.92)) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
                .onChange(of: showsThinkingRow) { _, thinking in
                    guard thinking else { return }
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.92)) {
                        proxy.scrollTo("brian-thinking", anchor: .bottom)
                    }
                }
                .onChange(of: showsReturnGreeting) { _, showing in
                    if !showing, let last = model.snapshot.messages.last {
                        DispatchQueue.main.async {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }

            if greetingActive {
                VStack(spacing: 14) {
                    Button {
                        revealChatTranscript()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 10, weight: .semibold))
                            Text("Scroll up to view your chat")
                                .font(BrianFont.ui(12, weight: .medium))
                        }
                        .foregroundStyle(BrianTheme.secondaryInk)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(BrianTheme.surface, in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(BrianTheme.border, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: 12) {
                        BrianMark(size: 34, state: brianBlobState)
                            .background(BrianHalo(mood: currentMood, size: 38, pulsing: brianBlobState != .idle))
                        Text(greetingText)
                            .font(NewSpiritFont.font(size: 32))
                            .foregroundStyle(BrianTheme.ink)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .opacity(Double(max(0, 1 - chatPullProgress * 1.25)))
                .scaleEffect(1 - (0.03 * chatPullProgress))
                .offset(y: 64 * chatPullProgress)
                .background(
                    ScrollPullGestureCapture(
                        progress: $chatPullProgress,
                        onReveal: { revealChatTranscript() }
                    )
                )
            }
        }
        .clipped()
    }

    private var bottomFadeGradient: some View {
        LinearGradient(
            stops: [
                .init(color: BrianTheme.canvas.opacity(0), location: 0.0),
                .init(color: BrianTheme.canvas.opacity(0.82), location: 0.38),
                .init(color: BrianTheme.canvas, location: 0.72),
                .init(color: BrianTheme.canvas, location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .allowsHitTesting(false)
    }

    private var floatingPillFadeFooter: some View {
        VStack(spacing: 8) {
            if !model.snapshot.pendingDialogs.isEmpty {
                DialogBar(dialogs: model.snapshot.pendingDialogs) { dialog, confirmed, value in
                    model.answerDialog(id: dialog.id, confirmed: confirmed, value: value)
                }
                .frame(maxWidth: 700)
                .padding(.horizontal, 24)
            }
            floatingNavPill
        }
        .padding(.top, 32)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
        .background(bottomFadeGradient)
    }

    private func bottomComposerArea(placeholder: String) -> some View {
        VStack(spacing: 8) {
            if !model.snapshot.pendingDialogs.isEmpty {
                DialogBar(dialogs: model.snapshot.pendingDialogs) { dialog, confirmed, value in
                    model.answerDialog(id: dialog.id, confirmed: confirmed, value: value)
                }
            }
            slashPopover
            composerDock(placeholder: placeholder)
        }
        .frame(maxWidth: 700)
        .padding(.horizontal, 24)
        .padding(.top, 38)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .background(bottomFadeGradient)
    }

    private func composerDock(placeholder: String) -> some View {
        VStack(spacing: 7) {
            HStack(alignment: .bottom, spacing: 8) {
                floatingNavPill
                composerCard(placeholder: placeholder)
            }
            composerFooterRow
        }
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

    // MARK: - Pill Composer (Matches Floating Nav Pill)

    private func composerCard(placeholder: String) -> some View {
        let trimmed = model.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let isStreaming = model.snapshot.phase == .streaming
        let canSteer = isStreaming && model.supportsStreamingSteer
        let hasContent = !trimmed.isEmpty || !attachments.isEmpty
        let canSend = hasContent && (model.snapshot.phase == .ready || canSteer)
        let activePlaceholder = canSteer ? "Send a follow-up while \(blobStore.displayName) works…" : placeholder
        return VStack(alignment: .leading, spacing: 6) {
            if !attachments.isEmpty {
                ComposerAttachmentStrip(attachments: attachments) { id in
                    attachments.removeAll { $0.id == id }
                }
            }
            if let notice = attachmentNotice {
                HStack(spacing: 6) {
                    Text(notice)
                        .font(BrianFont.ui(11))
                        .foregroundStyle(Color.red)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button {
                        attachmentNotice = nil
                    } label: {
                        BrianIcon(kind: .close, size: 10, strokeWidth: 1.8)
                            .foregroundStyle(BrianTheme.secondaryInk)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 8)
            }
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
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(BrianTheme.surface, in: Capsule())
                .padding(.horizontal, 4)
                .padding(.top, 2)
            }

            HStack(alignment: .bottom, spacing: 6) {
                SubtleIconButton(icon: .plus, label: "Attach files, toggle connectors, or pick skills") {
                    showsComposerMenu.toggle()
                }
                .popover(isPresented: $showsComposerMenu, arrowEdge: .top) {
                    ComposerMenuPopover(
                        model: model,
                        workbench: model.workbench,
                        onAttachFiles: {
                            showsComposerMenu = false
                            let result = ComposerAttachmentLoader.pickFiles()
                            if !result.attachments.isEmpty {
                                attachments.append(contentsOf: result.attachments)
                            }
                            attachmentNotice = result.error
                            composerFocused = true
                        },
                        onSelectSkill: { skill in
                            showsComposerMenu = false
                            let token = "/skill:\(skill.name) "
                            if model.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                model.prompt = token
                            } else if !model.prompt.hasPrefix(token) {
                                model.prompt = token + model.prompt
                            }
                            composerFocused = true
                        },
                        onInsertSlash: {
                            showsComposerMenu = false
                            if !model.prompt.hasPrefix("/") {
                                model.prompt = "/"
                            }
                            composerFocused = true
                        },
                        onOpenIntegrations: {
                            showsComposerMenu = false
                            destination = .integrations
                        }
                    )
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

                TextField(
                    selectedPin != nil && destination == .chat && model.activeProjectID == nil
                        ? "Reply to \(selectedPin!.title)…"
                        : activePlaceholder,
                    text: $model.prompt,
                    axis: .vertical
                )
                    .textFieldStyle(.plain)
                    .font(BrianFont.ui(14))
                    .foregroundStyle(BrianTheme.ink)
                    .lineLimit(1...6)
                    .focused($composerFocused)
                    .disabled(model.snapshot.phase != .ready && !isStreaming)
                    .onSubmit {
                        if canSend {
                            submitComposer()
                        }
                    }
                    .padding(.vertical, 6)
                    .padding(.leading, model.hasRpc ? 2 : 8)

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
                        BrianIcon(kind: .stop, size: 12, strokeWidth: 1.7)
                            .foregroundStyle(BrianTheme.ink)
                            .frame(width: 30, height: 30)
                            .background(BrianTheme.surface, in: Circle())
                            .overlay(
                                Circle()
                                    .strokeBorder(BrianTheme.border, lineWidth: 1)
                            )
                    }
                    .buttonStyle(BrianPressStyle())
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
                    .help("Stop generating")
                    .accessibilityLabel("Stop")
                }

                Button {
                    submitComposer()
                } label: {
                    BrianIcon(kind: .arrowUp, size: 14, strokeWidth: 2.0)
                        .foregroundStyle(canSend ? Color.white : BrianTheme.onAccent)
                        .frame(width: 30, height: 30)
                        .background {
                            ZStack {
                                Circle().fill(BrianTheme.accent.opacity(0.24))
                                Circle()
                                    .fill(currentMood.linear)
                                    .opacity(canSend ? 1 : 0)
                            }
                        }
                        .shadow(color: currentMood.primary.opacity(canSend ? 0.45 : 0), radius: 8, y: 2)
                        .scaleEffect(canSend ? 1 : 0.92)
                        .animation(BrianMotion.select, value: canSend)
                        .animation(.easeInOut(duration: 0.8), value: currentMood)
                }
                .buttonStyle(BrianPressStyle(pressedScale: 0.84))
                .disabled(!canSend)
                .keyboardShortcut(.return, modifiers: [.command])
                .help(isStreaming ? "Send while working (⌘↩)" : "Send (⌘↩)")
                .accessibilityLabel(isStreaming ? "Send while working" : "Send")
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 7)
        .frame(minHeight: 44)
        .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(composerFocused ? BrianTheme.borderStrong : BrianTheme.border, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.06), radius: 14, y: 4)
        .brianAura(
            cornerRadius: 22,
            mood: currentMood,
            strength: isStreaming ? 0.85 : (composerFocused ? 0.42 : 0),
            spinning: isStreaming
        )
        .animation(BrianMotion.select, value: isStreaming)
        .animation(BrianMotion.select, value: attachments.count)
    }

    private func submitComposer() {
        let trimmed = model.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachments.isEmpty else { return }
        guard model.snapshot.phase == .ready || (model.snapshot.phase == .streaming && model.supportsStreamingSteer) else { return }
        showsReturnGreeting = false

        let images = attachments.compactMap(\.promptImage)
        if !images.isEmpty && !model.hasRpc {
            attachmentNotice = "Image attachments require a live RPC connection."
            return
        }
        let textBlocks = attachments.compactMap(\.formattedContextBlock)
        var parts: [String] = []

        let isSlashCommand = trimmed.hasPrefix("/")
        if isSlashCommand {
            parts.append(trimmed)
        }

        if let pin = selectedPin, destination == .chat, model.activeProjectID == nil {
            let bodyPart = pin.body.isEmpty ? "" : "\n\(pin.body)"
            parts.append("[Replying to \(pin.kind.rawValue): \(pin.title)\(bodyPart)]")
            selectedPin = nil
        }

        if !textBlocks.isEmpty {
            parts.append(textBlocks.joined(separator: "\n\n"))
        }

        if !isSlashCommand {
            if !trimmed.isEmpty {
                parts.append(trimmed)
            } else if !images.isEmpty {
                parts.append("Please look at the attached image\(images.count == 1 ? "" : "s").")
            }
        }

        let composed = parts.joined(separator: "\n\n")
        model.prompt = ""
        attachments = []
        attachmentNotice = nil
        brianTabMode = .chat
        _ = model.send(composed, images: images)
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
                        .font(BrianFont.ui(12, weight: .medium))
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
                    .font(BrianFont.ui(12))
                    .foregroundStyle(BrianTheme.secondaryInk)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showsConnectionPopover, arrowEdge: .top) {
                connectionPopover
            }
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
                        .font(BrianFont.ui(12, weight: .medium))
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
    let subBrianRun: SubBrianRun?
    let forkEntryID: String?
    let canFork: Bool
    let onFork: (String) -> Void
    @State private var copied = false
    @State private var hovering = false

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
            .brianMessageEntrance(id: message.id, fromUser: true)

        case .assistant where message.text.isEmpty && !message.isComplete:
            // The thinking indicator stands in until the first words arrive.
            Color.clear.frame(height: 0)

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
                    .opacity(hovering || copied ? 1 : 0)
                    .offset(y: hovering || copied ? 0 : -3)
                    .allowsHitTesting(hovering || copied)
                    .animation(BrianMotion.hover, value: hovering)
                    .animation(BrianMotion.hover, value: copied)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .brianMessageEntrance(id: message.id, fromUser: false)

        case .status:
            if let run = subBrianRun {
                SubBrianRunCard(run: run)
            } else {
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
}

private struct ActiveSubBriansPopoverView: View {
    let runs: [SubBrianRun]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                BrianMark(size: 16, state: runs.contains { !$0.isComplete } ? .thinking : .idle)
                Text("Active Sub-Brians")
                    .font(BrianFont.ui(13.5, weight: .semibold))
                    .foregroundStyle(BrianTheme.ink)
                Spacer()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(runs.reversed()) { run in
                        SubBrianRunCard(run: run, compact: true)
                    }
                }
            }
            .frame(maxHeight: 280)
        }
        .padding(14)
        .frame(width: 360)
    }
}

private struct SubBrianRunCard: View {
    let run: SubBrianRun
    var compact: Bool = false
    @State private var expanded = true
    @State private var expandedTaskIDs: Set<String> = []

    private var title: String {
        switch run.mode {
        case .parallel:
            return "\(run.tasks.count) Parallel Sub-Brians"
        case .chain:
            return "\(run.tasks.count)-Step Sub-Brian Chain"
        case .single:
            return "Sub-Brian"
        }
    }

    private var statusBadge: String {
        if !run.isComplete {
            if run.tasks.count > 1 {
                return "\(run.completedCount + run.failedCount)/\(run.tasks.count) done"
            }
            return "Running…"
        }
        if run.failedCount > 0 {
            return "\(run.failedCount) failed"
        }
        return run.tasks.count > 1 ? "\(run.completedCount) done" : "Done"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    BrianMark(size: 16, state: run.isComplete ? .idle : .thinking)
                    Text(title)
                        .font(BrianFont.ui(12.5, weight: .semibold))
                        .foregroundStyle(BrianTheme.ink)
                    Spacer()
                    Text(statusBadge)
                        .font(BrianFont.ui(11, weight: .medium))
                        .foregroundStyle(run.failedCount > 0 ? Color.red : (run.isComplete ? BrianTheme.secondaryInk : BrianTheme.accent))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(BrianTheme.surface, in: Capsule())
                    BrianIcon(kind: .chevronDown, size: 11, strokeWidth: 1.75)
                        .foregroundStyle(BrianTheme.secondaryInk)
                        .rotationEffect(.degrees(expanded ? 0 : -90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(run.tasks) { task in
                        let isTaskExpanded = expandedTaskIDs.contains(task.id)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .center, spacing: 8) {
                                Circle()
                                    .fill(taskDotColor(task.status))
                                    .frame(width: 6.5, height: 6.5)

                                Text(task.agent)
                                    .font(BrianFont.ui(11, weight: .semibold))
                                    .foregroundStyle(BrianTheme.ink)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(BrianTheme.surface, in: Capsule())

                                Text(task.task.isEmpty ? "Working…" : task.task)
                                    .font(BrianFont.ui(12))
                                    .foregroundStyle(BrianTheme.ink.opacity(0.9))
                                    .lineLimit(isTaskExpanded ? nil : 1)

                                Spacer(minLength: 4)

                                if task.turns > 0 {
                                    Text("\(task.turns)t")
                                        .font(BrianFont.ui(10.5))
                                        .foregroundStyle(BrianTheme.secondaryInk)
                                }

                                if !compact && (!task.output.isEmpty || task.errorMessage != nil) {
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.14)) {
                                            if isTaskExpanded {
                                                expandedTaskIDs.remove(task.id)
                                            } else {
                                                expandedTaskIDs.insert(task.id)
                                            }
                                        }
                                    } label: {
                                        Text(isTaskExpanded ? "Hide" : "Output")
                                            .font(BrianFont.ui(11, weight: .medium))
                                            .foregroundStyle(BrianTheme.secondaryInk)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            if isTaskExpanded {
                                if let err = task.errorMessage, !err.isEmpty {
                                    Text(err)
                                        .font(BrianFont.ui(12))
                                        .foregroundStyle(.red)
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                } else if !task.output.isEmpty {
                                    MarkdownText(text: task.output, fontSize: 12.5)
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(BrianTheme.canvas.opacity(0.65), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(BrianTheme.border.opacity(0.8), lineWidth: 0.75)
                        )
                    }
                }
            }
        }
        .padding(compact ? 10 : 12)
        .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(BrianTheme.border, lineWidth: 1)
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func taskDotColor(_ status: SubBrianTaskStatus) -> Color {
        switch status {
        case .running:
            return BrianTheme.accent
        case .completed:
            return Color(red: 0.24, green: 0.62, blue: 0.36)
        case .failed:
            return Color.red
        }
    }
}

private struct NavPillIconButton: View {
    let icon: BrianIcon.Kind
    let label: String
    let selected: Bool
    var mood: BrianMood = .timeOfDay()
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            BrianIcon(kind: icon, size: 15, strokeWidth: selected ? 1.9 : 1.6)
                .foregroundStyle(selected ? BrianTheme.accent : (hovering ? BrianTheme.ink : BrianTheme.secondaryInk))
                .frame(width: 32, height: 32)
                .background {
                    ZStack {
                        Circle()
                            .fill(BrianTheme.hoverFill)
                            .opacity(hovering && !selected ? 1 : 0)
                        if selected {
                            Circle()
                                .fill(mood.linear)
                                .opacity(0.24)
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                    }
                }
                .scaleEffect(hovering && !selected ? 1.06 : 1)
                .animation(BrianMotion.hover, value: hovering)
                .animation(BrianMotion.select, value: selected)
                .contentShape(Circle())
        }
        .buttonStyle(BrianPressStyle())
        .help(label)
        .accessibilityLabel(label)
        .onHover { hovering = $0 }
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

private struct ScrollPullGestureCapture: NSViewRepresentable {
    @Binding var progress: CGFloat
    let onReveal: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(progress: $progress, onReveal: onReveal)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.attach(to: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.progress = $progress
        context.coordinator.onReveal = onReveal
        context.coordinator.attach(to: nsView)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class Coordinator {
        var progress: Binding<CGFloat>
        var onReveal: () -> Void
        private weak var hostView: NSView?
        private var monitor: Any?
        private var accumulated: CGFloat = 0
        private var revealed = false
        private var resetWorkItem: DispatchWorkItem?
        private let revealDistance: CGFloat = 140

        init(progress: Binding<CGFloat>, onReveal: @escaping () -> Void) {
            self.progress = progress
            self.onReveal = onReveal
        }

        deinit {
            detach()
        }

        func attach(to view: NSView) {
            hostView = view
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self else { return event }
                return self.handleScroll(event)
            }
        }

        func detach() {
            resetWorkItem?.cancel()
            resetWorkItem = nil
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            hostView = nil
        }

        private func handleScroll(_ event: NSEvent) -> NSEvent? {
            guard !revealed,
                  let view = hostView,
                  let window = view.window,
                  event.window === window
            else {
                return event
            }
            let localPoint = view.convert(event.locationInWindow, from: nil)
            guard view.bounds.contains(localPoint) else {
                return event
            }

            let rawDelta = event.hasPreciseScrollingDeltas
                ? event.scrollingDeltaY
                : event.scrollingDeltaY * 14

            if rawDelta == 0 && event.phase != .ended && event.phase != .cancelled {
                return nil
            }

            resetWorkItem?.cancel()

            accumulated = max(0, accumulated + rawDelta)
            let normalized = min(1, accumulated / revealDistance)

            if normalized >= 0.72 {
                revealed = true
                accumulated = 0
                DispatchQueue.main.async { [weak self] in
                    self?.onReveal()
                }
                return nil
            }

            DispatchQueue.main.async { [weak self] in
                guard let self, !self.revealed else { return }
                self.progress.wrappedValue = normalized
            }

            if event.phase == .ended || event.phase == .cancelled {
                snapBack()
            } else if !event.hasPreciseScrollingDeltas {
                let item = DispatchWorkItem { [weak self] in
                    self?.snapBack()
                }
                resetWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
            }
            return nil
        }

        private func snapBack() {
            guard !revealed else { return }
            accumulated = 0
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.revealed else { return }
                withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                    self.progress.wrappedValue = 0
                }
            }
        }
    }
}
#endif
