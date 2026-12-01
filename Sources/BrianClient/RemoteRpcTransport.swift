import Foundation

/// Bridges `BrianSession` to a remote `brian serve` instance over:
/// - `GET  /v1/rpc/events`  (Server-Sent Events streaming JSON-RPC stdout/stderr lines)
/// - `POST /v1/rpc/command` (authenticated JSON-RPC command lines)
///
/// Guarantees that outbound commands wait until the SSE stream is actually
/// subscribed (HTTP 200) so startup `get_state`/`get_available_models` responses
/// are never dropped, and automatically reconnects if the stream drops.
final class RemoteRpcTransport: NSObject, RpcTransport, URLSessionDataDelegate, @unchecked Sendable {
    var onStdout: ((Data) -> Void)?
    var onStderr: ((Data) -> Void)?
    var onExit: ((Int32) -> Void)?
    var onReconnect: (() -> Void)?

    private let endpoint: ServeEndpoint
    private let lock = NSLock()
    private let connectedCondition = NSCondition()
    private let writeQueue = DispatchQueue(label: "brian.remote.rpc.write")
    private var sseSession: URLSession?
    private var sseTask: URLSessionDataTask?
    private let commandSession: URLSession
    private var lineBuffer = Data()
    private var currentEvent: String?
    private var didStart = false
    private var stopped = false
    private var isConnected = false
    private var hasEverConnected = false
    private var reconnectAttempt = 0

    init(endpoint: ServeEndpoint) {
        self.endpoint = endpoint
        let cmdConfig = URLSessionConfiguration.ephemeral
        cmdConfig.timeoutIntervalForRequest = 30
        cmdConfig.timeoutIntervalForResource = 60
        self.commandSession = URLSession(configuration: cmdConfig)
        super.init()
    }

    func start() throws {
        guard endpoint.protectsToken else {
            throw BrianClientError(message: ServeAddress.cleartextRemoteMessage)
        }
        lock.lock()
        if didStart {
            lock.unlock()
            throw BrianClientError(message: "Remote RPC transport is already running.")
        }
        didStart = true
        stopped = false
        lock.unlock()

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3600
        config.timeoutIntervalForResource = 0
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        lock.lock()
        sseSession = session
        lock.unlock()
        openStream(using: session)
    }

    private func openStream(using session: URLSession) {
        var request = URLRequest(url: endpoint.url(path: "/v1/rpc/events"))
        request.httpMethod = "GET"
        request.setValue("Bearer \(endpoint.token)", forHTTPHeaderField: "Authorization")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let task = session.dataTask(with: request)
        lock.lock()
        guard !stopped else {
            lock.unlock()
            return
        }
        sseTask = task
        lineBuffer.removeAll(keepingCapacity: true)
        currentEvent = nil
        lock.unlock()
        task.resume()
    }

    private func setConnected(_ connected: Bool) {
        connectedCondition.lock()
        isConnected = connected
        if connected {
            connectedCondition.broadcast()
        }
        connectedCondition.unlock()
    }

    private func waitUntilConnected(timeout: TimeInterval) -> Bool {
        let deadline = Date(timeIntervalSinceNow: timeout)
        connectedCondition.lock()
        defer { connectedCondition.unlock() }
        while !isConnected {
            if lock.sync(operation: { stopped }) { return false }
            if !connectedCondition.wait(until: deadline) {
                return isConnected
            }
        }
        return true
    }

    func write(_ data: Data) throws {
        guard endpoint.protectsToken else {
            throw BrianClientError(message: ServeAddress.cleartextRemoteMessage)
        }
        let isStopped = lock.sync { stopped }
        if isStopped {
            throw BrianClientError(message: "Remote RPC connection is closed.")
        }
        guard let text = String(data: data, encoding: .utf8) else { return }
        let lines = text
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return }

        writeQueue.async { [weak self] in
            guard let self else { return }
            guard self.waitUntilConnected(timeout: 15) else {
                if !self.lock.sync(operation: { self.stopped }) {
                    self.onStderr?(Data("Timed out waiting for remote RPC event stream.\n".utf8))
                }
                return
            }
            for line in lines {
                if self.lock.sync(operation: { self.stopped }) { return }
                var request = URLRequest(url: self.endpoint.url(path: "/v1/rpc/command"))
                request.httpMethod = "POST"
                request.setValue("Bearer \(self.endpoint.token)", forHTTPHeaderField: "Authorization")
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = Data(line.utf8)

                let semaphore = DispatchSemaphore(value: 0)
                var failedMessage: String?
                let task = self.commandSession.dataTask(with: request) { data, response, error in
                    if let error {
                        failedMessage = error.localizedDescription
                    } else if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                        let bodyError = data.flatMap { JSONLookup.object(from: $0) }.flatMap { JSONLookup.string($0["error"]) }
                        failedMessage = bodyError ?? "Remote RPC command failed (HTTP \(http.statusCode))."
                    }
                    semaphore.signal()
                }
                task.resume()
                _ = semaphore.wait(timeout: .now() + 35)
                if let failedMessage {
                    self.onStderr?(Data((failedMessage + "\n").utf8))
                }
            }
        }
    }

    func closeInput() {
        terminate()
    }

    func terminate() {
        let (task, session) = lock.sync { () -> (URLSessionDataTask?, URLSession?) in
            stopped = true
            let t = sseTask
            let s = sseSession
            sseTask = nil
            sseSession = nil
            return (t, s)
        }
        connectedCondition.lock()
        isConnected = false
        connectedCondition.broadcast()
        connectedCondition.unlock()
        task?.cancel()
        session?.invalidateAndCancel()
        commandSession.invalidateAndCancel()
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            onStderr?(Data("Remote RPC stream failed (HTTP \(http.statusCode)).\n".utf8))
            completionHandler(.cancel)
            return
        }
        let wasReconnect = lock.sync { () -> Bool in
            let prev = hasEverConnected
            hasEverConnected = true
            reconnectAttempt = 0
            return prev
        }
        setConnected(true)
        completionHandler(.allow)
        if wasReconnect {
            onReconnect?()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        var emitted: [(event: String?, payload: Data)] = []
        lock.sync {
            guard !stopped else { return }
            lineBuffer.append(data)
            while let newlineIndex = lineBuffer.firstIndex(of: 0x0A) {
                var rawLine = lineBuffer.subdata(in: 0..<newlineIndex)
                lineBuffer.removeSubrange(0...newlineIndex)
                if rawLine.last == 0x0D {
                    rawLine.removeLast()
                }
                guard let line = String(data: rawLine, encoding: .utf8) else { continue }
                if line.isEmpty {
                    currentEvent = nil
                    continue
                }
                if line.hasPrefix(":") {
                    continue
                }
                if line.hasPrefix("event:") {
                    currentEvent = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                    continue
                }
                if line.hasPrefix("data:") {
                    var payload = String(line.dropFirst(5))
                    if payload.hasPrefix(" ") {
                        payload.removeFirst()
                    }
                    emitted.append((currentEvent, Data((payload + "\n").utf8)))
                }
            }
        }
        for item in emitted {
            if item.event == "rpc_restarted" {
                onReconnect?()
            } else if item.event == "stderr" {
                onStderr?(item.payload)
            } else {
                onStdout?(item.payload)
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        setConnected(false)
        let (shouldReconnect, delay, activeSession) = lock.sync { () -> (Bool, TimeInterval, URLSession?) in
            if stopped { return (false, 0, nil) }
            sseTask = nil
            reconnectAttempt += 1
            let backoff = min(5.0, 1.5 * Double(reconnectAttempt))
            return (true, backoff, sseSession)
        }
        guard shouldReconnect, let activeSession else { return }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            if self.lock.sync(operation: { self.stopped }) { return }
            self.openStream(using: activeSession)
        }
    }
}

private extension NSLock {
    func sync<T>(operation: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try operation()
    }
}
