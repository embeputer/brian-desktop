import Foundation

/// Exposes an optional user-chosen local folder and/or the encrypted Vault to a remote `brian serve`
/// instance over an outbound SSE connection (`GET /v1/bridge/events` + `POST /v1/bridge/response`).
/// Every file operation is strictly sandboxed inside `rootURL`.
public final class LocalFolderGateway: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    public typealias VaultActionHandler = (
        _ action: String,
        _ params: [String: Any],
        _ completion: @escaping @Sendable (Result<Any, Error>) -> Void
    ) -> Void

    public let endpoint: ServeEndpoint
    public let rootURL: URL?
    public let onVaultAction: VaultActionHandler?

    private let lock = NSLock()
    private let workQueue = DispatchQueue(label: "brian.local-folder-gateway")
    private var session: URLSession?
    private var sseTask: URLSessionDataTask?
    private var sseBuffer = Data()
    private var stopped = false

    public init(endpoint: ServeEndpoint, rootURL: URL?, onVaultAction: VaultActionHandler? = nil) {
        self.endpoint = endpoint
        self.rootURL = rootURL?.standardizedFileURL.resolvingSymlinksInPath()
        self.onVaultAction = onVaultAction
        super.init()
    }

    private func eventsURL() -> URL? {
        var components = URLComponents(url: endpoint.baseURL, resolvingAgainstBaseURL: false)
        components?.path = "/v1/bridge/events"
        var items: [URLQueryItem] = []
        if let rootURL {
            items.append(URLQueryItem(name: "folderName", value: rootURL.lastPathComponent))
            items.append(URLQueryItem(name: "folderPath", value: rootURL.path))
        }
        if onVaultAction != nil {
            items.append(URLQueryItem(name: "vault", value: "1"))
        }
        if !items.isEmpty {
            components?.queryItems = items
        }
        return components?.url
    }

    public func start() {
        lock.lock()
        guard !stopped, sseTask == nil else {
            lock.unlock()
            return
        }
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60 * 60 * 24
        config.timeoutIntervalForResource = 60 * 60 * 24
        let urlSession = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = urlSession

        guard let url = eventsURL() else {
            lock.unlock()
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(endpoint.token)", forHTTPHeaderField: "Authorization")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let task = urlSession.dataTask(with: request)
        self.sseTask = task
        lock.unlock()
        task.resume()
    }

    public func stop() {
        lock.lock()
        stopped = true
        let task = sseTask
        let urlSession = session
        sseTask = nil
        session = nil
        lock.unlock()
        task?.cancel()
        urlSession?.invalidateAndCancel()
    }

    // MARK: - URLSessionDataDelegate

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        guard !stopped else {
            lock.unlock()
            return
        }
        sseBuffer.append(data)
        let frames = extractFrames(&sseBuffer)
        lock.unlock()

        for frame in frames {
            handleFrame(frame)
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let isStopped = stopped
        sseTask = nil
        lock.unlock()
        guard !isStopped else { return }
        // Auto-reconnect after a brief pause if the remote server restarts.
        workQueue.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            self?.reconnectIfNeeded()
        }
    }

    private func reconnectIfNeeded() {
        lock.lock()
        guard !stopped, sseTask == nil, let urlSession = session else {
            lock.unlock()
            return
        }
        guard let url = eventsURL() else {
            lock.unlock()
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(endpoint.token)", forHTTPHeaderField: "Authorization")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let task = urlSession.dataTask(with: request)
        self.sseTask = task
        lock.unlock()
        task.resume()
    }

    private func extractFrames(_ buffer: inout Data) -> [String] {
        var out: [String] = []
        let sepLF = Data([0x0A, 0x0A])
        let sepCRLF = Data([0x0D, 0x0A, 0x0D, 0x0A])
        while true {
            let rLF = buffer.range(of: sepLF)
            let rCRLF = buffer.range(of: sepCRLF)
            let range: Range<Data.Index>?
            switch (rLF, rCRLF) {
            case let (a?, b?): range = a.lowerBound <= b.lowerBound ? a : b
            case let (a?, nil): range = a
            case let (nil, b?): range = b
            case (nil, nil): range = nil
            }
            guard let found = range else { break }
            let frameData = buffer.subdata(in: buffer.startIndex..<found.lowerBound)
            buffer.removeSubrange(buffer.startIndex..<found.upperBound)
            if let text = String(data: frameData, encoding: .utf8) {
                out.append(text)
            }
        }
        return out
    }

    private func handleFrame(_ frame: String) {
        var eventName = "message"
        var dataLines: [String] = []
        for rawLine in frame.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = String(rawLine)
            if line.isEmpty || line.hasPrefix(":") { continue }
            if line.hasPrefix("event:") {
                eventName = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("data:") {
                var value = String(line.dropFirst(5))
                if value.hasPrefix(" ") { value.removeFirst() }
                dataLines.append(value)
            }
        }
        guard eventName == "request", !dataLines.isEmpty else { return }
        let joined = dataLines.joined(separator: "\n")
        guard let jsonData = joined.data(using: .utf8),
              let payload = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let id = payload["id"] as? String,
              let action = payload["action"] as? String else {
            return
        }
        let params = payload["params"] as? [String: Any] ?? [:]
        if action.hasPrefix("vault_") {
            guard let vaultHandler = self.onVaultAction else {
                self.sendResponse(id: id, ok: false, result: nil, error: "Vault bridge is not enabled in Brian Desktop.")
                return
            }
            vaultHandler(action, params) { [weak self] outcome in
                guard let self else { return }
                switch outcome {
                case .success(let result):
                    self.sendResponse(id: id, ok: true, result: result, error: nil)
                case .failure(let error):
                    self.sendResponse(id: id, ok: false, result: nil, error: error.localizedDescription)
                }
            }
            return
        }
        workQueue.async { [weak self] in
            guard let self else { return }
            guard let rootURL = self.rootURL else {
                self.sendResponse(
                    id: id,
                    ok: false,
                    result: nil,
                    error: "No local folder is shared from Brian Desktop right now."
                )
                return
            }
            do {
                let result = try Self.execute(action: action, params: params, rootURL: rootURL)
                self.sendResponse(id: id, ok: true, result: result, error: nil)
            } catch {
                self.sendResponse(id: id, ok: false, result: nil, error: error.localizedDescription)
            }
        }
    }

    private func sendResponse(id: String, ok: Bool, result: Any?, error: String?) {
        var components = URLComponents(url: endpoint.baseURL, resolvingAgainstBaseURL: false)
        components?.path = "/v1/bridge/response"
        guard let url = components?.url else { return }

        var body: [String: Any] = ["id": id, "ok": ok]
        if let result { body["result"] = result }
        if let error { body["error"] = error }
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = data
        req.timeoutInterval = 30
        req.setValue("Bearer \(endpoint.token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        URLSession.shared.dataTask(with: req).resume()
    }

    // MARK: - Sandboxed Local Filesystem Operations

    public static func resolveSafePath(_ relativePath: String?, inside rootURL: URL) throws -> URL {
        let root = rootURL.standardizedFileURL.resolvingSymlinksInPath()
        let cleaned = (relativePath ?? ".").trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate: URL
        if cleaned.isEmpty || cleaned == "." {
            candidate = root
        } else if cleaned.hasPrefix("/") {
            throw NSError(domain: "LocalFolderGateway", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Path must be relative to the shared folder root."
            ])
        } else {
            candidate = root.appendingPathComponent(cleaned).standardizedFileURL
        }

        // Resolve existing parent symlinks so even new files cannot escape the root.
        let resolved: URL
        if FileManager.default.fileExists(atPath: candidate.path) {
            resolved = candidate.resolvingSymlinksInPath()
        } else {
            let parent = candidate.deletingLastPathComponent().resolvingSymlinksInPath()
            resolved = parent.appendingPathComponent(candidate.lastPathComponent).standardizedFileURL
        }

        let rootPath = root.path.hasSuffix("/") ? String(root.path.dropLast()) : root.path
        let targetPath = resolved.path.hasSuffix("/") ? String(resolved.path.dropLast()) : resolved.path
        guard targetPath == rootPath || targetPath.hasPrefix(rootPath + "/") else {
            throw NSError(domain: "LocalFolderGateway", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Access denied: path escapes the shared folder."
            ])
        }
        return resolved
    }

    public static func execute(action: String, params: [String: Any], rootURL: URL) throws -> String {
        let fm = FileManager.default
        switch action {
        case "list":
            let dir = try resolveSafePath(params["path"] as? String, inside: rootURL)
            let entries = try fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )
            let sorted = entries.sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
            let lines: [String] = sorted.prefix(300).map { url in
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                let isDir = values?.isDirectory == true
                return isDir ? "\(url.lastPathComponent)/" : url.lastPathComponent
            }
            return lines.isEmpty ? "(empty directory)" : lines.joined(separator: "\n")

        case "read":
            guard let path = params["path"] as? String, !path.isEmpty else {
                throw NSError(domain: "LocalFolderGateway", code: 3, userInfo: [NSLocalizedDescriptionKey: "path is required"])
            }
            let file = try resolveSafePath(path, inside: rootURL)
            let data = try Data(contentsOf: file)
            if data.count > 2 * 1024 * 1024 {
                throw NSError(domain: "LocalFolderGateway", code: 4, userInfo: [NSLocalizedDescriptionKey: "File exceeds 2 MB limit."])
            }
            guard let text = String(data: data, encoding: .utf8) else {
                throw NSError(domain: "LocalFolderGateway", code: 5, userInfo: [NSLocalizedDescriptionKey: "File is not valid UTF-8 text."])
            }
            return text

        case "write":
            guard let path = params["path"] as? String, !path.isEmpty else {
                throw NSError(domain: "LocalFolderGateway", code: 3, userInfo: [NSLocalizedDescriptionKey: "path is required"])
            }
            guard let content = params["content"] as? String else {
                throw NSError(domain: "LocalFolderGateway", code: 6, userInfo: [NSLocalizedDescriptionKey: "content is required"])
            }
            let file = try resolveSafePath(path, inside: rootURL)
            let parent = file.deletingLastPathComponent()
            if !fm.fileExists(atPath: parent.path) {
                try fm.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            try content.write(to: file, atomically: true, encoding: .utf8)
            return "Wrote \(content.utf8.count) bytes to \(path)"

        case "search":
            guard let query = (params["query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty else {
                throw NSError(domain: "LocalFolderGateway", code: 7, userInfo: [NSLocalizedDescriptionKey: "query is required"])
            }
            let base = try resolveSafePath(params["path"] as? String, inside: rootURL)
            let rootPath = rootURL.standardizedFileURL.resolvingSymlinksInPath().path
            var matches: [String] = []
            if let enumerator = fm.enumerator(
                at: base,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) {
                for case let url as URL in enumerator {
                    if matches.count >= 100 { break }
                    let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                    guard values?.isRegularFile == true, (values?.fileSize ?? 0) <= 512 * 1024 else { continue }
                    guard let content = try? String(contentsOf: url, encoding: .utf8) else { continue }
                    let resolvedURL = url.standardizedFileURL.resolvingSymlinksInPath()
                    let rel = resolvedURL.path.hasPrefix(rootPath + "/")
                        ? String(resolvedURL.path.dropFirst(rootPath.count + 1))
                        : resolvedURL.lastPathComponent
                    for (idx, line) in content.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
                        if line.localizedCaseInsensitiveContains(query) {
                            matches.append("\(rel):\(idx + 1): \(line.prefix(200))")
                            if matches.count >= 100 { break }
                        }
                    }
                }
            }
            return matches.isEmpty ? "No matches for '\(query)'." : matches.joined(separator: "\n")

        default:
            throw NSError(domain: "LocalFolderGateway", code: 8, userInfo: [NSLocalizedDescriptionKey: "Unsupported action: \(action)"])
        }
    }
}
