#if os(macOS)
import BrianClient
import Foundation

@MainActor
final class DesktopModel: ObservableObject {
    @Published private(set) var snapshot: SessionSnapshot = .disconnected
    @Published private(set) var settings: ConnectionSettings?
    @Published private(set) var welcomeSeen: Bool
    @Published private(set) var isBusy = false
    @Published var isChoosingConnection = false
    @Published var needsConversationalSetup = false
    @Published private(set) var isUsingRemoteRpc = false
    @Published var setupError: String?
    @Published var prompt = ""
    @Published var executablePath = ""
    @Published var remoteAddress = ""
    @Published var remoteToken = ""
    @Published private(set) var projects: [BrianProject] = []
    @Published private(set) var activeProjectID: UUID?
    @Published private(set) var sharedLocalFolder: URL?

    let workbench = AgentWorkbench()
    let goals = GoalsStore()
    let home = HomePinboardStore()
    let vault = VaultController()

    private static let sharedLocalFolderKey = "brian.sharedLocalFolderPath"
    private let store: ConnectionSettingsStore
    private let projectsStore: ProjectsStore
    private var dismissedConversationalSetup = false
    private let homeDirectory: URL
    private var workingDirectory: URL
    private var homeSessionFile: String?
    private var pendingSessionFileToOpen: String?
    private var pendingDefaultModelToPersist: (provider: String, modelID: String)?
    private let modelPersistenceQueue = DispatchQueue(label: "dev.brian.desktop.model-persistence", qos: .utility)
    private var dreamStartMessageCount: Int?
    private var scoutStartMessageCount: Int?
    private var rpc: BrianSession?
    private var serve: ServeSession?
    private var folderGateway: LocalFolderGateway?

    init(
        store: ConnectionSettingsStore = ConnectionSettingsStore(),
        projectsStore: ProjectsStore = ProjectsStore()
    ) {
        self.store = store
        self.projectsStore = projectsStore
        welcomeSeen = store.hasSeenWelcome()
        homeDirectory = FileManager.default.homeDirectoryForCurrentUser
        workingDirectory = homeDirectory
        projects = projectsStore.loadProjects()
        homeSessionFile = projectsStore.loadHomeSessionFile()
        pendingSessionFileToOpen = homeSessionFile
        if let saved = store.load() {
            settings = saved
            executablePath = saved.executablePath
            remoteAddress = saved.remoteAddress
            remoteToken = saved.remoteToken
        }
        if let savedFolder = UserDefaults.standard.string(forKey: Self.sharedLocalFolderKey),
           !savedFolder.isEmpty,
           FileManager.default.fileExists(atPath: savedFolder) {
            sharedLocalFolder = URL(fileURLWithPath: savedFolder)
        }
        workbench.onCatalogLoaded = { [weak self] catalog in
            self?.home.importNightlyDreamRuns(catalog.routineRuns, routines: catalog.routines)
        }
        workbench.onSkillsChanged = { [weak self] in
            guard let self, self.hasRpc, self.snapshot.phase != .streaming else { return }
            if self.settings?.mode == .remote {
                self.refreshSurface()
                return
            }
            guard !self.executablePath.isEmpty else { return }
            self.pendingSessionFileToOpen = self.snapshot.sessionFile ?? (self.activeProjectID != nil ? self.activeProject?.sessionFile : self.homeSessionFile)
            self.openRPC(executable: URL(fileURLWithPath: self.executablePath))
        }
    }

    var activeProject: BrianProject? {
        guard let activeProjectID else { return nil }
        return projects.first { $0.id == activeProjectID }
    }

    var workingDirectoryPath: String { workingDirectory.path }

    var launchStep: FirstLaunchStep {
        FirstLaunch.step(
            welcomeSeen: welcomeSeen,
            hasSavedConnection: settings != nil,
            choosingConnection: isChoosingConnection
        )
    }

    var showsSetup: Bool {
        launchStep == .setup
    }

    func continueFromWelcome() {
        store.markWelcomeSeen()
        welcomeSeen = true
    }

    var canCancelSetup: Bool {
        settings != nil && isChoosingConnection
    }

    func connectIfNeeded() {
        guard rpc == nil, serve == nil, !showsSetup, !isBusy else { return }
        guard let settings else { return }
        switch settings.mode {
        case .local:
            startLocal()
        case .remote:
            startRemote()
        }
    }

    func startLocal() {
        guard !isBusy else { return }
        let fromSetup = showsSetup
        isBusy = true
        setupError = nil
        let typed = executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let saved = ConnectionSettings(
            mode: .local,
            executablePath: typed,
            remoteAddress: remoteAddress,
            remoteToken: remoteToken
        )
        store.save(saved)
        settings = saved
        if fromSetup {
            isChoosingConnection = true
        }
        snapshot.phase = .launching
        snapshot.statusLine = "Looking for brian…"
        let environment = ProcessInfo.processInfo.environment
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result(catching: { try Self.locateLocalBrian(explicitPath: typed, environment: environment) })
            DispatchQueue.main.async {
                self?.finishLocal(result, returnToSetup: fromSetup)
            }
        }
    }

    private var remoteProbeGeneration = 0
    private var isProbingRemote = false

    func startRemote() {
        guard !isBusy else { return }
        let fromSetup = showsSetup
        switch ServeAddress.parse(address: remoteAddress, token: remoteToken) {
        case .failure(let error):
            setupError = error.message
        case .success(let endpoint):
            setupError = nil
            if fromSetup {
                isBusy = true
                isProbingRemote = true
                remoteProbeGeneration += 1
                let generation = remoteProbeGeneration
                ServeSession.verifyReachable(endpoint: endpoint) { [weak self] result in
                    DispatchQueue.main.async {
                        guard let self, self.remoteProbeGeneration == generation else { return }
                        self.isProbingRemote = false
                        self.isBusy = false
                        switch result {
                        case .failure(let error):
                            self.setupError = error.message
                        case .success:
                            self.commitRemoteConnection(endpoint)
                        }
                    }
                }
            } else {
                commitRemoteConnection(endpoint)
            }
        }
    }

    private func commitRemoteConnection(_ endpoint: ServeEndpoint) {
        isChoosingConnection = false
        let saved = ConnectionSettings(
            mode: .remote,
            executablePath: executablePath,
            remoteAddress: endpoint.baseURL.absoluteString,
            remoteToken: endpoint.token
        )
        store.save(saved)
        settings = saved
        remoteAddress = saved.remoteAddress
        openServe(endpoint)
    }

    func cancelSetup() {
        guard canCancelSetup, !isBusy || isProbingRemote else { return }
        if isProbingRemote {
            remoteProbeGeneration += 1
            isProbingRemote = false
            isBusy = false
        }
        isChoosingConnection = false
        setupError = nil
        connectIfNeeded()
    }

    func changeConnection() {
        guard !isBusy else { return }
        stopSessions()
        setupError = nil
        isChoosingConnection = true
    }

    func reconnect() {
        guard let settings, !isBusy else { return }
        switch settings.mode {
        case .local:
            pendingSessionFileToOpen = activeProjectID != nil ? activeProject?.sessionFile : homeSessionFile
            startLocal()
        case .remote:
            startRemote()
        }
    }

    func send() {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if let rpc {
            do {
                try rpc.sendPrompt(text)
                prompt = ""
            } catch {
                snapshot.statusLine = error.localizedDescription
            }
            return
        }
        if let serve {
            guard snapshot.phase == .ready else { return }
            serve.sendPrompt(text)
            prompt = ""
        }
    }

    /// Whether a full RPC session (local or remote SSE/RPC bridge) is active.
    var hasRpc: Bool { rpc != nil }

    /// Whether prompts can carry images. Available whenever an RPC session is active (local or remote).
    var supportsImages: Bool { rpc != nil }

    /// Whether follow-up prompts can be steered while a turn is already streaming.
    var supportsStreamingSteer: Bool { rpc != nil }

    /// Send a prompt from outside the main composer (the quick chat). Returns whether it went out.
    @discardableResult
    func send(_ text: String, images: [PromptImage] = []) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if let rpc {
            do {
                try rpc.sendPrompt(trimmed, images: images)
                return true
            } catch {
                snapshot.statusLine = error.localizedDescription
                return false
            }
        }
        if let serve {
            guard snapshot.phase == .ready else { return false }
            serve.sendPrompt(trimmed)
            return true
        }
        return false
    }

    /// Answer a permission prompt or choice Brian is waiting on.
    func answerDialog(id: String, confirmed: Bool? = nil, value: String? = nil) {
        performRPC { try $0.answerDialog(id: id, confirmed: confirmed, value: value) }
    }

    func abort() {
        try? rpc?.abort()
        serve?.cancelPrompt()
    }

    func insertCommand(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        prompt = "/\(trimmed) "
    }

    func refreshSurface() {
        if rpc != nil {
            performRPC { try $0.refreshCapabilities() }
        }
        if settings?.mode == .remote {
            workbench.reload(executablePath: "", workingDirectory: workingDirectory)
            serve?.fetchStatus()
        }
    }

    func useModel(provider: String, modelID: String) {
        let trimmedProvider = provider.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModel = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedProvider.isEmpty, !trimmedModel.isEmpty else { return }
        pendingDefaultModelToPersist = (trimmedProvider, trimmedModel)
        performRPC { try $0.setModel(provider: trimmedProvider, modelID: trimmedModel) }
    }

    private func persistDefaultModelInBackground(provider: String, modelID: String) {
        let endpoint = workbench.remoteEndpoint
        let mode = settings?.mode
        let execPath = executablePath
        let cwd = workingDirectory
        let environment = ProcessInfo.processInfo.environment
        modelPersistenceQueue.async {
            if mode == .remote, let endpoint {
                let client = BrianCliClient(
                    executable: URL(fileURLWithPath: "/usr/bin/env"),
                    workingDirectory: cwd,
                    environment: environment,
                    runner: RemoteServeCommandRunner(endpoint: endpoint)
                )
                _ = try? client.run(.modelSet(provider: provider, modelID: modelID))
            } else if !execPath.isEmpty {
                let client = BrianCliClient(
                    executable: URL(fileURLWithPath: execPath),
                    workingDirectory: cwd,
                    environment: environment,
                    runner: ProcessCommandRunner()
                )
                _ = try? client.run(.modelSet(provider: provider, modelID: modelID))
            }
        }
    }

    func useThinkingLevel(_ level: String) {
        performRPC { try $0.setThinkingLevel(level) }
    }

    func startNewSession() {
        performRPC { try $0.newSession() }
    }

    func renameSession(_ name: String) {
        performRPC { try $0.setSessionName(name) }
    }

    func openSessionFile(_ path: String) {
        performRPC { try $0.switchSession(path: path) }
    }

    func forkSession(entryID: String) {
        performRPC { try $0.fork(entryID: entryID) }
    }

    func cloneSession() {
        performRPC { try $0.cloneSession() }
    }

    // MARK: - Continuous Home + Focused Projects

    func selectHome() {
        guard activeProjectID != nil else { return }
        persistCurrentSessionFile()
        activeProjectID = nil
        switchWorkspace(directory: homeDirectory, savedSessionFile: homeSessionFile)
    }

    func selectProject(_ id: UUID) {
        guard activeProjectID != id,
              let project = projects.first(where: { $0.id == id }) else { return }
        persistCurrentSessionFile()
        activeProjectID = id
        switchWorkspace(
            directory: URL(fileURLWithPath: project.directoryPath),
            savedSessionFile: project.sessionFile
        )
    }

    @discardableResult
    func createProject(name: String, directoryURL: URL) -> BrianProject {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmed.isEmpty ? directoryURL.lastPathComponent : trimmed
        let project = BrianProject(name: resolvedName, directoryPath: directoryURL.path)
        projects.insert(project, at: 0)
        projectsStore.saveProjects(projects)
        selectProject(project.id)
        return project
    }

    func renameProject(_ id: UUID, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = projects.firstIndex(where: { $0.id == id }) else { return }
        projects[index].name = trimmed
        projectsStore.saveProjects(projects)
    }

    func removeProject(_ id: UUID) {
        let wasActive = activeProjectID == id
        projects.removeAll { $0.id == id }
        projectsStore.saveProjects(projects)
        if wasActive {
            activeProjectID = nil
            switchWorkspace(directory: homeDirectory, savedSessionFile: homeSessionFile)
        }
    }

    private func persistCurrentSessionFile() {
        guard let file = snapshot.sessionFile, !file.isEmpty else { return }
        if let activeProjectID,
           let index = projects.firstIndex(where: { $0.id == activeProjectID }) {
            if projects[index].sessionFile != file {
                projects[index].sessionFile = file
                projectsStore.saveProjects(projects)
            }
        } else if homeSessionFile != file {
            homeSessionFile = file
            projectsStore.saveHomeSessionFile(file)
        }
    }

    private func switchWorkspace(directory: URL, savedSessionFile: String?) {
        workingDirectory = directory
        pendingSessionFileToOpen = savedSessionFile
        guard settings?.mode != .remote else { return }
        if !executablePath.isEmpty {
            openRPC(executable: URL(fileURLWithPath: executablePath))
        } else {
            startLocal()
        }
    }

    private func startDesktopBridge(endpoint: ServeEndpoint, folder: URL?) {
        folderGateway?.stop()
        let validFolder = folder.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        let vaultController = self.vault
        let gateway = LocalFolderGateway(
            endpoint: endpoint,
            rootURL: validFolder,
            onVaultAction: { action, params, completion in
                vaultController.handleBridgeAction(action, params: params, completion: completion)
            }
        )
        gateway.start()
        folderGateway = gateway
    }

    func pickLocalFolder(_ directory: URL) {
        let normalized = directory.standardizedFileURL
        sharedLocalFolder = normalized
        UserDefaults.standard.set(normalized.path, forKey: Self.sharedLocalFolderKey)
        if settings?.mode == .remote {
            if let endpoint = workbench.remoteEndpoint {
                startDesktopBridge(endpoint: endpoint, folder: normalized)
            }
            return
        }
        activeProjectID = nil
        switchWorkspace(directory: normalized, savedSessionFile: nil)
    }

    func stopSharingLocalFolder() {
        sharedLocalFolder = nil
        UserDefaults.standard.removeObject(forKey: Self.sharedLocalFolderKey)
        if settings?.mode == .remote {
            if let endpoint = workbench.remoteEndpoint {
                startDesktopBridge(endpoint: endpoint, folder: nil)
            } else {
                folderGateway?.stop()
                folderGateway = nil
            }
            return
        }
        folderGateway?.stop()
        folderGateway = nil
        activeProjectID = nil
        switchWorkspace(directory: homeDirectory, savedSessionFile: homeSessionFile)
    }

    func refreshRemoteStatus() {
        serve?.fetchStatus()
    }

    func stop() {
        rpc?.stop()
        serve?.stop()
        folderGateway?.stop()
        folderGateway = nil
    }

    private static func locateLocalBrian(explicitPath: String, environment: [String: String]) throws -> URL {
        if !explicitPath.isEmpty {
            guard let existing = BrianExecutableResolver.resolve(explicitPath: explicitPath, environment: environment) else {
                throw BrianClientError(message: "Couldn't find \(explicitPath).")
            }
            return existing
        }
        return try LocalBrianSetup.resolveOrInstall(explicitPath: nil, environment: environment, runner: ProcessCommandRunner())
    }

    private func finishLocal(_ result: Result<URL, Error>, returnToSetup: Bool) {
        isBusy = false
        switch result {
        case .failure(let error):
            let message = error.localizedDescription
            setupError = message
            snapshot = SessionSnapshot(
                phase: .failed(message),
                messages: snapshot.messages,
                statusLine: message,
                stderr: snapshot.stderr,
                modelLabel: snapshot.modelLabel,
                sessionID: snapshot.sessionID,
                sessionName: snapshot.sessionName,
                sessionFile: snapshot.sessionFile,
                thinkingLevel: snapshot.thinkingLevel,
                commands: snapshot.commands,
                models: snapshot.models,
                thinkingLevels: snapshot.thinkingLevels,
                forkPoints: snapshot.forkPoints,
                remoteSummary: snapshot.remoteSummary
            )
            if returnToSetup {
                isChoosingConnection = true
            }
        case .success(let url):
            executablePath = url.path
            if var saved = settings {
                saved.executablePath = url.path
                saved.mode = .local
                store.save(saved)
                settings = saved
            }
            isChoosingConnection = false
            if !dismissedConversationalSetup && !BrianCli.isSetUp() {
                needsConversationalSetup = true
            }
            openRPC(executable: url)
            workbench.reload(executablePath: url.path, workingDirectory: workingDirectory)
        }
    }

    func completeConversationalSetup() {
        needsConversationalSetup = false
        if settings?.mode != .remote, !executablePath.isEmpty {
            pendingSessionFileToOpen = snapshot.sessionFile ?? (activeProjectID != nil ? activeProject?.sessionFile : homeSessionFile)
            openRPC(executable: URL(fileURLWithPath: executablePath))
        }
        refreshSurface()
    }

    func skipConversationalSetup() {
        dismissedConversationalSetup = true
        needsConversationalSetup = false
    }

    func openConversationalSetup() {
        dismissedConversationalSetup = false
        needsConversationalSetup = true
    }

    func runDreamNow() {
        guard !home.isDreaming, !home.isScouting else { return }
        let prompt = HomePinboardStore.dreamPrompt(activeGoals: goals.goals)
        dreamStartMessageCount = snapshot.messages.count
        home.isDreaming = true
        if !send(prompt) {
            home.isDreaming = false
            dreamStartMessageCount = nil
        }
    }

    func runScoutNow() {
        guard !home.isScouting, !home.isDreaming else { return }
        let prompt = HomePinboardStore.scoutPrompt(activeGoals: goals.goals)
        scoutStartMessageCount = snapshot.messages.count
        home.isScouting = true
        if !send(prompt) {
            home.isScouting = false
            scoutStartMessageCount = nil
        }
    }

    func setProactiveScoutingEnabled(_ enabled: Bool) {
        home.proactiveScoutingEnabled = enabled
        guard workbench.remoteEndpoint != nil || !executablePath.isEmpty else { return }
        let routinePrompt = HomePinboardStore.proactiveScoutRoutinePrompt
        let existing = workbench.routines.filter { $0.type == "task" && $0.payload == routinePrompt }
        if enabled {
            guard existing.isEmpty else { return }
            workbench.perform(
                .routinesAdd(text: routinePrompt, when: "tomorrow 9am", every: "daily", task: true),
                executablePath: executablePath,
                workingDirectory: workingDirectory
            )
        } else {
            for routine in existing {
                workbench.perform(
                    .routinesRemove(id: routine.id),
                    executablePath: executablePath,
                    workingDirectory: workingDirectory
                )
            }
        }
    }

    func resetDesktop() {
        stopSessions()
        workbench.remoteEndpoint = nil
        remoteProbeGeneration += 1
        isProbingRemote = false
        store.reset()
        home.reset()
        goals.reset()
        projectsStore.reset()
        BrianBlobStore.shared.reset()
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: AppearancePreference.solidKey)
        defaults.removeObject(forKey: AppearancePreference.transparencyKey)
        defaults.removeObject(forKey: AppearancePreference.blurKey)
        defaults.removeObject(forKey: QuickChatController.enabledKey)
        defaults.removeObject(forKey: QuickChatController.voiceKey)
        defaults.removeObject(forKey: QuickChatController.speakKey)
        defaults.removeObject(forKey: QuickChatController.screenshotKey)
        defaults.removeObject(forKey: Self.sharedLocalFolderKey)
        BrianHomeTabPersistence.reset(defaults: defaults)
        sharedLocalFolder = nil
        settings = nil
        welcomeSeen = false
        isBusy = false
        isChoosingConnection = false
        needsConversationalSetup = false
        dismissedConversationalSetup = false
        setupError = nil
        prompt = ""
        executablePath = ""
        remoteAddress = ""
        remoteToken = ""
        projects = []
        activeProjectID = nil
        workingDirectory = homeDirectory
        homeSessionFile = nil
        pendingSessionFileToOpen = nil
        dreamStartMessageCount = nil
        scoutStartMessageCount = nil
        snapshot = .disconnected
    }

    func setNightlyDreamEnabled(_ enabled: Bool) {
        home.nightlyDreamEnabled = enabled
        guard workbench.remoteEndpoint != nil || !executablePath.isEmpty else { return }
        let routinePrompt = HomePinboardStore.nightlyDreamRoutinePrompt
        let allDreamRoutines = workbench.routines.filter { HomePinboardStore.isNightlyDreamRoutine($0) }
        let currentRoutines = allDreamRoutines.filter { $0.payload == routinePrompt }
        let legacyRoutines = allDreamRoutines.filter { $0.payload != routinePrompt }
        var commands: [BrianCliCommand] = []
        if enabled {
            commands.append(contentsOf: legacyRoutines.map { .routinesRemove(id: $0.id) })
            if currentRoutines.isEmpty {
                commands.append(.routinesAdd(text: routinePrompt, when: "tomorrow 2am", every: "daily", task: true))
            }
        } else {
            commands.append(contentsOf: allDreamRoutines.map { .routinesRemove(id: $0.id) })
        }
        workbench.performSequence(
            commands,
            executablePath: executablePath,
            workingDirectory: workingDirectory
        )
    }

    private func openRPC(executable: URL) {
        stopSessions()
        workbench.remoteEndpoint = nil
        let environment = ProcessInfo.processInfo.environment
        let configuration: BrianLaunchConfiguration
        var openedSavedSession = false
        if let raw = environment["BRIAN_ARGS"]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            configuration = BrianLaunchConfiguration.fromEnvironment(
                executableURL: executable,
                environment: environment,
                workingDirectory: workingDirectory
            )
        } else {
            var extraArgs: [String] = []
            if let pending = pendingSessionFileToOpen,
               FileManager.default.fileExists(atPath: pending) {
                extraArgs = ["--session", pending]
                pendingSessionFileToOpen = nil
                openedSavedSession = true
            } else if activeProjectID == nil {
                extraArgs = ["--continue"]
                openedSavedSession = true
            }
            configuration = BrianLaunchConfiguration.rpcChild(
                executableURL: executable,
                extraArguments: extraArgs,
                workingDirectory: workingDirectory
            )
        }
        let session = BrianSession(configuration: configuration)
        session.surfacesDialogs = true
        session.onChange = { [weak self] snapshot in
            self?.publish(snapshot)
        }
        rpc = session
        do {
            try session.start()
            try session.refreshCapabilities()
            if openedSavedSession {
                try session.loadMessages()
            }
        } catch {
            publish(session.snapshot)
        }
    }

    private func openServe(_ endpoint: ServeEndpoint) {
        stopSessions()
        workbench.remoteEndpoint = endpoint
        startDesktopBridge(endpoint: endpoint, folder: sharedLocalFolder)
        let session = ServeSession(endpoint: endpoint)
        session.onChange = { [weak self] snapshot in
            self?.publish(snapshot)
        }
        session.onStatusSummary = { [weak self] summary in
            DispatchQueue.main.async {
                guard let self else { return }
                if summary.isSetUp == false && !self.dismissedConversationalSetup {
                    self.needsConversationalSetup = true
                }
                if summary.rpcSupported == true && self.rpc == nil {
                    self.openRemoteRPC(endpoint)
                }
            }
        }
        serve = session
        session.connect()
        session.fetchStatus()
        workbench.reload(executablePath: "", workingDirectory: workingDirectory)
    }

    private func openRemoteRPC(_ endpoint: ServeEndpoint) {
        serve?.stop()
        serve = nil
        let session = BrianSession(remoteEndpoint: endpoint)
        session.surfacesDialogs = true
        session.onChange = { [weak self] snapshot in
            self?.publish(snapshot)
        }
        rpc = session
        isUsingRemoteRpc = true
        do {
            try session.start()
            try session.refreshCapabilities()
            try session.loadMessages()
        } catch {
            isUsingRemoteRpc = false
            publish(SessionSnapshot(
                phase: .failed(error.localizedDescription),
                messages: [],
                statusLine: error.localizedDescription,
                stderr: "",
                modelLabel: "",
                sessionID: "",
                sessionName: "",
                sessionFile: nil,
                thinkingLevel: "",
                commands: [],
                models: [],
                thinkingLevels: [],
                forkPoints: [],
                remoteSummary: nil
            ))
        }
    }

    private func stopSessions() {
        rpc?.stop()
        serve?.stop()
        folderGateway?.stop()
        rpc = nil
        serve = nil
        folderGateway = nil
        isUsingRemoteRpc = false
    }

    private func performRPC(_ body: (BrianSession) throws -> Void) {
        guard let rpc else {
            snapshot.statusLine = "That needs a local brian session."
            return
        }
        do {
            try body(rpc)
        } catch {
            snapshot.statusLine = error.localizedDescription
        }
    }

    private func publish(_ snapshot: SessionSnapshot) {
        let apply = { [weak self] in
            guard let self else { return }
            if self.home.isDreaming {
                if self.snapshot.phase == .streaming, case .ready = snapshot.phase {
                    let start = self.dreamStartMessageCount ?? snapshot.messages.count
                    let newMessages = start <= snapshot.messages.count ? snapshot.messages.dropFirst(start) : snapshot.messages[...]
                    if let reply = newMessages.last(where: { $0.role == .assistant })?.text,
                       !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.home.recordDream(summary: reply)
                    }
                    self.home.isDreaming = false
                    self.dreamStartMessageCount = nil
                } else if case .failed = snapshot.phase {
                    self.home.isDreaming = false
                    self.dreamStartMessageCount = nil
                }
            }
            if self.home.isScouting {
                if self.snapshot.phase == .streaming, case .ready = snapshot.phase {
                    let start = self.scoutStartMessageCount ?? snapshot.messages.count
                    let newMessages = start <= snapshot.messages.count ? snapshot.messages.dropFirst(start) : snapshot.messages[...]
                    if let reply = newMessages.last(where: { $0.role == .assistant })?.text {
                        self.home.recordScoutOpportunity(output: reply)
                    }
                    self.home.isScouting = false
                    self.scoutStartMessageCount = nil
                } else if case .failed = snapshot.phase {
                    self.home.isScouting = false
                    self.scoutStartMessageCount = nil
                }
            }
            self.snapshot = snapshot
            if let pendingModel = self.pendingDefaultModelToPersist,
               snapshot.modelLabel?.localizedCaseInsensitiveContains(pendingModel.modelID) == true {
                self.pendingDefaultModelToPersist = nil
                self.persistDefaultModelInBackground(provider: pendingModel.provider, modelID: pendingModel.modelID)
            }
            if let pending = self.pendingSessionFileToOpen,
               snapshot.phase == .ready,
               FileManager.default.fileExists(atPath: pending) {
                self.pendingSessionFileToOpen = nil
                if snapshot.sessionFile != pending {
                    self.openSessionFile(pending)
                }
            } else if snapshot.phase == .ready {
                self.pendingSessionFileToOpen = nil
                self.persistCurrentSessionFile()
            }
        }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }
}
#endif
