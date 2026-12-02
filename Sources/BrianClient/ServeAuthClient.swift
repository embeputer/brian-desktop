import Foundation

public struct RemoteAuthProvider: Identifiable, Equatable, Sendable, Decodable {
    public let id: String
    public let name: String
    public let connected: Bool
    public let methods: [String]

    public init(id: String, name: String, connected: Bool, methods: [String]) {
        self.id = id
        self.name = name
        self.connected = connected
        self.methods = methods
    }
}

public struct RemoteAuthPromptOption: Identifiable, Equatable, Sendable, Decodable {
    public let id: String
    public let label: String
    public let description: String?
}

public struct RemoteAuthPrompt: Equatable, Sendable, Decodable {
    public let type: String
    public let message: String
    public let placeholder: String?
    public let options: [RemoteAuthPromptOption]?
}

public struct RemoteAuthEvent: Equatable, Sendable, Decodable {
    public let type: String
    public let message: String?
    public let url: String?
    public let instructions: String?
    public let userCode: String?
    public let verificationUri: String?
}

public struct RemoteAuthLoginState: Equatable, Sendable, Decodable {
    public let id: String
    public let provider: String
    public let method: String
    public let status: String
    public let events: [RemoteAuthEvent]
    public let pendingPrompt: RemoteAuthPrompt?
    public let error: String?
    public let defaultModel: String?
}

public enum ServeAuthError: LocalizedError, Equatable {
    case unsupportedServer
    case httpStatus(Int, String)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .unsupportedServer:
            return "Your remote Brian server doesn't support in-app sign-in yet. Run `brian update && brian wake` on the server (or `brian connect` over SSH)."
        case .httpStatus(let code, let detail):
            return detail.isEmpty ? "Server returned HTTP \(code)." : detail
        case .invalidResponse:
            return "Unexpected response from Brian server."
        }
    }
}

public struct ServeAuthClient: Sendable {
    public let endpoint: ServeEndpoint
    private let session: URLSession

    public init(endpoint: ServeEndpoint, session: URLSession = .shared) {
        self.endpoint = endpoint
        self.session = session
    }

    public func listProviders() async throws -> [RemoteAuthProvider] {
        struct Response: Decodable {
            let providers: [RemoteAuthProvider]
        }
        let response: Response = try await request(path: "/v1/auth/providers", method: "GET", body: nil)
        return response.providers
    }

    public func startLogin(provider: String, method: String? = nil) async throws -> RemoteAuthLoginState {
        var payload: [String: String] = ["provider": provider]
        if let method { payload["method"] = method }
        let body = try JSONSerialization.data(withJSONObject: payload)
        return try await request(path: "/v1/auth/login/start", method: "POST", body: body)
    }

    public func pollLogin(id: String) async throws -> RemoteAuthLoginState {
        let escaped = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return try await request(path: "/v1/auth/login/\(escaped)", method: "GET", body: nil)
    }

    public func answerPrompt(id: String, value: String) async throws -> RemoteAuthLoginState {
        let escaped = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let body = try JSONSerialization.data(withJSONObject: ["value": value])
        return try await request(path: "/v1/auth/login/\(escaped)/answer", method: "POST", body: body)
    }

    public func cancelLogin(id: String) async {
        let escaped = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        struct CancelResp: Decodable { let ok: Bool }
        let _: CancelResp? = try? await request(path: "/v1/auth/login/\(escaped)/cancel", method: "POST", body: nil)
    }

    public func logout(provider: String) async throws {
        struct LogoutResp: Decodable { let ok: Bool }
        let body = try JSONSerialization.data(withJSONObject: ["provider": provider])
        let _: LogoutResp = try await request(path: "/v1/auth/logout", method: "POST", body: body)
    }

    private func request<T: Decodable>(path: String, method: String, body: Data?) async throws -> T {
        var components = URLComponents(url: endpoint.baseURL, resolvingAgainstBaseURL: false)
        components?.path = path
        guard let url = components?.url else { throw ServeAuthError.invalidResponse }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 30
        req.setValue("Bearer \(endpoint.token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw ServeAuthError.invalidResponse
        }
        if http.statusCode == 404 || http.statusCode == 501 {
            throw ServeAuthError.unsupportedServer
        }
        guard (200..<300).contains(http.statusCode) else {
            let detail = Self.extractError(from: data)
            throw ServeAuthError.httpStatus(http.statusCode, detail)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private static func extractError(from data: Data) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = obj["error"] as? String {
            return err
        }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
