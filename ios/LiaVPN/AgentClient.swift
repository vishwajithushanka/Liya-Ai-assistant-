import Foundation

// MARK: - Wire models (match `vpn/backend/server.js`)

struct VpnNode: Identifiable, Decodable {
    let id: String
    let country: String
    let city: String
    let flag: String?
    let ping: Int?
    let load: Int?

    var title: String { "\(flag ?? "🌐") \(country) · \(city)" }
    var capacity: String { load.map { "\($0)% load" } ?? "" }
}

struct NodesResponse: Decodable {
    let ok: Bool?
    let nodes: [VpnNode]?
}

struct ConnectResponse: Decodable {
    let ok: Bool?
    let config: String?
    let exitIp: String?
    let country: String?
    let city: String?
    let error: String?
}

/// What the app needs to bring a tunnel up.
struct ConnectInfo {
    let config: String
    let exitIp: String
    let country: String
    let city: String

    var exitLabel: String {
        if country.isEmpty && city.isEmpty { return exitIp }
        return "\(country)\(city.isEmpty ? "" : " · \(city)")"
    }
}

struct AgentError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

// MARK: - Agent API client

/// Thin client for the zero-dependency Lia agent:
/// `GET /api/health`, `GET /api/nodes`, `POST /api/connect`, `POST /api/disconnect`, `GET /api/usage`.
final class AgentClient {
    private let base: URL
    private let token: String
    private let deviceId: String

    init?(baseURL: String, token: String, deviceId: String) {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), url.scheme != nil, url.host != nil else {
            return nil
        }
        self.base = url
        self.token = token
        self.deviceId = deviceId
    }

    private func makeRequest(_ path: String, method: String, body: Data?) throws -> URLRequest {
        var root = base.absoluteString
        while root.hasSuffix("/") { root.removeLast() }
        guard let url = URL(string: root + path) else {
            throw AgentError(message: "Bad agent URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 15
        request.setValue(deviceId, forHTTPHeaderField: "x-device-id")
        request.setValue("application/json", forHTTPHeaderField: "accept")
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "authorization")
        }
        if let body = body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "content-type")
        }
        return request
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw AgentError(message: "Agent answered HTTP \(http.statusCode) \(text.prefix(140))")
        }
        return data
    }

    func health() async -> Bool {
        do {
            _ = try await perform(try makeRequest("/api/health", method: "GET", body: nil))
            return true
        } catch {
            return false
        }
    }

    func nodes() async throws -> [VpnNode] {
        let data = try await perform(try makeRequest("/api/nodes", method: "GET", body: nil))
        return try JSONDecoder().decode(NodesResponse.self, from: data).nodes ?? []
    }

    func connect(nodeId: String, dataSaver: Bool) async throws -> ConnectInfo {
        let payload: [String: Any] = [
            "node": nodeId,
            "protocol": "wireguard",
            "dataSaver": dataSaver
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let data = try await perform(try makeRequest("/api/connect", method: "POST", body: body))
        let response = try JSONDecoder().decode(ConnectResponse.self, from: data)
        guard response.ok == true, let config = response.config, !config.isEmpty else {
            throw AgentError(message: response.error ?? "Agent returned no WireGuard config")
        }
        return ConnectInfo(
            config: config,
            exitIp: response.exitIp ?? "",
            country: response.country ?? "",
            city: response.city ?? ""
        )
    }

    func disconnect() async {
        guard let request = try? makeRequest("/api/disconnect", method: "POST", body: Data("{}".utf8)) else { return }
        _ = try? await perform(request)
    }
}
