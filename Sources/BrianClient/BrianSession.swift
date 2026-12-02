import Foundation

/// A client of one local `brian --mode rpc` process.
///
/// There is no handshake. The child reads JSON commands on stdin and writes
/// JSON responses and session events on stdout, one record per LF-terminated line.
/// Closing stdin asks Brian to shut down.
public final class BrianSession {
    public private(set) var snapshot: SessionSnapshot
    public var onChange: ((SessionSnapshot) -> Void)?

    private let configuration: BrianLaunchConfiguration
    private let transport: RpcTransport
    private let lock = NSLock()
    private let writeLock = NSLock()
    private var reducer: RpcReducer
    private var framer = JsonlFramer()
    private var requestNumber = 0
    private var started = false
    private var stopped = false

    public convenience init(configuration: BrianLaunchConfiguration) {
        self.init(configuration: configuration, transport: ProcessRpcTransport(configuration: configuration))
    }

    public convenience init(remoteEndpoint: ServeEndpoint) {
        let placeholder = BrianLaunchConfiguration(
            executableURL: URL(fileURLWithPath: "/usr/bin/env"),
            arguments: [],
            workingDirectory: nil,
            extraEnvironment: [:]
        )
        let transport = RemoteRpcTransport(endpoint: remoteEndpoint)
        self.init(configuration: placeholder, transport: transport)
        transport.onReconnect = { [weak self] in
            try? self?.refreshCapabilities()
            try? self?.loadMessages()
        }
    }

    deinit {
        stop()
    }

    init(configuration: BrianLaunchConfiguration, transport: RpcTransport) {
        self.configuration = configuration
        self.transport = transport
        let reducer = RpcReducer()
        self.reducer = reducer
        self.snapshot = reducer.snapshot
        transport.onStdout = { [weak self] data in
            self?.ingestStdout(data)
        }
        transport.onStderr = { [weak self] data in
            self?.ingestStderr(data)
        }
        transport.onExit = { [weak self] code in
            self?.ingestExit(code)
        }
    }

    public func start() throws {
        try mutateStart()
        do {
            try transport.start()
        } catch {
            mutate { $0.noteFailure(error.localizedDescription) }
            throw error
        }
        do {
            try write(type: "get_state", fields: [:])
        } catch {
            mutate { $0.noteFailure(error.localizedDescription) }
            throw error
        }
    }

    /// Whether permission prompts and choices are held for `answerDialog` instead of cancelled.
    /// Turn this on only when the UI shows `snapshot.pendingDialogs`.
    public var surfacesDialogs: Bool {
        get { lock.sync { reducer.surfacesDialogs } }
        set { lock.sync { reducer.surfacesDialogs = newValue } }
    }

    public enum StreamingBehavior: String, Sendable {
        case steer
        case followUp
    }

    public func sendPrompt(
        _ text: String,
        images: [PromptImage] = [],
        streamingBehavior: StreamingBehavior? = nil
    ) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !images.isEmpty else { return }
        let (running, isStreaming) = lock.sync { (started && !stopped, reducer.snapshot.phase == .streaming) }
        guard running else {
            throw BrianClientError(message: "Not connected to brian.")
        }
        let resolvedBehavior = streamingBehavior ?? (isStreaming ? .steer : nil)
        if isStreaming {
            mutate { $0.noteQueuedPrompt(trimmed) }
        } else {
            mutate { $0.noteOutgoingPrompt(trimmed) }
        }
        do {
            var fields: [String: Any] = ["message": trimmed]
            if !images.isEmpty { fields["images"] = images.map(\.wireObject) }
            if let resolvedBehavior { fields["streamingBehavior"] = resolvedBehavior.rawValue }
            try write(type: "prompt", fields: fields)
        } catch {
            mutate { $0.noteSendFailure(error.localizedDescription) }
            throw error
        }
    }

    /// Answer a pending dialog: `confirmed` for a confirm, `value` for a select, neither to cancel.
    public func answerDialog(id: String, confirmed: Bool? = nil, value: String? = nil) throws {
        try requireRunning()
        var object: [String: Any] = ["id": id, "type": "extension_ui_response"]
        if let confirmed {
            object["confirmed"] = confirmed
        } else if let value {
            object["value"] = value
        } else {
            object["cancelled"] = true
        }
        try writeRaw(RpcWire.line(object))
        mutate { $0.resolveDialog(id) }
    }

    public func abort() throws {
        try write(type: "abort", fields: [:])
    }

    /// Ask the running session for slash commands, models, thinking levels, and fork points.
    public func refreshCapabilities() throws {
        try requireRunning()
        try write(type: "get_state", fields: [:])
        try write(type: "get_commands", fields: [:])
        try write(type: "get_available_models", fields: [:])
        try write(type: "get_available_thinking_levels", fields: [:])
        try write(type: "get_fork_messages", fields: [:])
    }

    public func loadMessages() throws {
        try requireRunning()
        try write(type: "get_messages", fields: [:])
    }

    public func setModel(provider: String, modelID: String) throws {
        let providerID = provider.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !providerID.isEmpty, !model.isEmpty else {
            throw BrianClientError(message: "A provider and model id are required.")
        }
        try requireRunning()
        try write(type: "set_model", fields: ["provider": providerID, "modelId": model])
        try write(type: "get_state", fields: [:])
    }

    public func setThinkingLevel(_ level: String) throws {
        let trimmed = level.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw BrianClientError(message: "A thinking level is required.")
        }
        try requireRunning()
        try write(type: "set_thinking_level", fields: ["level": trimmed])
        try write(type: "get_state", fields: [:])
    }

    public func newSession() throws {
        try requireRunning()
        try write(type: "new_session", fields: [:])
        try reloadSessionRecords()
    }

    public func switchSession(path: String) throws {
        let sessionPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sessionPath.isEmpty else {
            throw BrianClientError(message: "A session file path is required.")
        }
        try requireRunning()
        try write(type: "switch_session", fields: ["sessionPath": sessionPath])
        try reloadSessionRecords()
        try write(type: "get_fork_messages", fields: [:])
    }

    public func setSessionName(_ name: String) throws {
        try requireRunning()
        try write(type: "set_session_name", fields: ["name": name])
        try write(type: "get_state", fields: [:])
    }

    public func fork(entryID: String) throws {
        let id = entryID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw BrianClientError(message: "A message id is required.")
        }
        try requireRunning()
        try write(type: "fork", fields: ["entryId": id])
        try reloadSessionRecords()
    }

    public func cloneSession() throws {
        try requireRunning()
        try write(type: "clone", fields: [:])
        try reloadSessionRecords()
    }

    /// Close stdin, then signal the child if it is still running.
    public func stop() {
        let shouldStop = lock.sync { () -> Bool in
            if stopped { return false }
            stopped = true
            return true
        }
        guard shouldStop else { return }
        transport.closeInput()
        transport.terminate()
    }

    private func mutateStart() throws {
        try lock.sync {
            if started {
                throw BrianClientError(message: "brian is already running.")
            }
            started = true
        }
        mutate { $0.noteLaunching(executablePath: configuration.executableURL.path) }
    }

    private func requireRunning() throws {
        let running = lock.sync { started && !stopped }
        guard running else {
            throw BrianClientError(message: "Not connected to brian.")
        }
    }

    private func reloadSessionRecords() throws {
        try write(type: "get_messages", fields: [:])
        try write(type: "get_state", fields: [:])
    }

    private func write(type: String, fields: [String: Any]) throws {
        let id = lock.sync { () -> String in
            requestNumber += 1
            return "req_\(requestNumber)"
        }
        var object: [String: Any] = ["id": id, "type": type]
        for (key, value) in fields {
            object[key] = value
        }
        try writeRaw(RpcWire.line(object))
    }

    private func writeRaw(_ data: Data) throws {
        try writeLock.sync {
            try transport.write(data)
        }
    }

    private func writeExtensionCancel(id: String) {
        let object: [String: Any] = [
            "cancelled": true,
            "id": id,
            "type": "extension_ui_response",
        ]
        guard let data = try? RpcWire.line(object) else { return }
        try? writeRaw(data)
    }

    private func ingestStdout(_ data: Data) {
        let lines = lock.sync { () -> [Data] in
            if data.isEmpty {
                return framer.finish()
            }
            return framer.append(data)
        }
        consume(lines)
    }

    private func ingestStderr(_ data: Data) {
        guard let text = String(data: data, encoding: .utf8), !text.isEmpty else { return }
        mutate { $0.noteStderr(text) }
    }

    private func ingestExit(_ code: Int32) {
        let leftover = lock.sync { framer.finish() }
        consume(leftover)
        mutate { $0.noteExit(code: code) }
    }

    private func consume(_ lines: [Data]) {
        var cancellations: [String] = []
        mutate { reducer in
            for line in lines {
                for effect in reducer.apply(line) {
                    switch effect {
                    case .cancelExtensionUI(let id):
                        cancellations.append(id)
                    }
                }
            }
        }
        for id in cancellations {
            writeExtensionCancel(id: id)
        }
    }

    private func mutate(_ body: (inout RpcReducer) -> Void) {
        let updated = lock.sync { () -> SessionSnapshot in
            body(&reducer)
            snapshot = reducer.snapshot
            return snapshot
        }
        onChange?(updated)
    }
}

private extension NSLock {
    func sync<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
